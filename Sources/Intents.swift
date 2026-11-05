import AppIntents
import AppKit
import UniformTypeIdentifiers


@available(macOS 13.0, *)
struct AddFilesToShelfIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Files to Shelf"
    static var description = IntentDescription("Adds files to a new shelf, or appends to an existing shelf.")

    @Parameter(title: "Files", description: "The files to add to a shelf.")
    var files: [IntentFile]

    @Parameter(title: "New Shelf", description: "Show added files in new shelf.", default: false)
    var newShelf: Bool

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$files) to a shelf") { \.$newShelf } }

    func perform() async throws -> some IntentResult {
        let urls: [URL] = files.compactMap { f in
            if let u = f.fileURL { return u }
            let dest = Dirs.unique(f.filename, in: Dirs.temp("Shortcuts"))
            return (try? f.data.write(to: dest)) != nil ? dest : nil
        }
        let force = newShelf
        await MainActor.run {
            let items = urls.map { ShelfItem(file: $0) }
            if force { ShelfManager.shared.newShelf(items: items) } else { ShelfManager.shared.deliverInbound(items) }
        }
        return .result()
    }
}

@available(macOS 13.0, *)
struct CreateNewShelfIntent: AppIntent {
    static var title: LocalizedStringResource = "Create New Shelf"
    static var description = IntentDescription("Create a new empty shelf.")
    func perform() async throws -> some IntentResult {
        await MainActor.run { _ = ShelfManager.shared.newShelf() }
        return .result()
    }
}

@available(macOS 13.0, *)
struct CreateClipboardShelfIntent: AppIntent {
    static var title: LocalizedStringResource = "Create Shelf from Clipboard"
    static var description = IntentDescription("Opens a new shelf with the contents of your clipboard.")
    func perform() async throws -> some IntentResult {
        await MainActor.run { ShelfManager.shared.newShelfFromClipboard() }
        return .result()
    }
}

@available(macOS 13.0, *)
struct ReopenLastShelfIntent: AppIntent {
    static var title: LocalizedStringResource = "Reopen Last Shelf"
    static var description = IntentDescription("Reopen your most recently closed shelf.")
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let had = await MainActor.run { () -> Bool in
            guard !ShelfManager.shared.recent.isEmpty else { return false }
            ShelfManager.shared.restorePrevious()
            return true
        }
        return had ? .result(dialog: "") : .result(dialog: "There's no recently closed shelf to reopen.")
    }
}

@available(macOS 13.0, *)
struct GetFilesFromShelfIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Files from Current Shelf"
    static var description = IntentDescription("Returns the files from the currently visible shelf so you can pass them to other actions.")

    @Parameter(title: "Close shelf", description: "Closes the shelf automatically after the action completes.", default: false)
    var closeShelf: Bool

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let close = closeShelf
        let urls: [URL]? = await MainActor.run {
            let m = ShelfManager.shared
            guard let w = m.lastActive.flatMap({ w in m.windows.contains(w) ? w : nil }) ?? m.windows.last(where: \.isVisible) else { return nil }
            let u = w.shelf.items.compactMap(\.url)
            if close && !w.shelf.pinned { m.close(w) }
            return u
        }
        guard let urls else { throw IntentError.message("Cannot get files as there is no visible shelf.") }
        return .result(value: urls.map { IntentFile(fileURL: $0, filename: $0.lastPathComponent) })
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case message(String)
    var localizedStringResource: LocalizedStringResource {
        switch self { case .message(let m): LocalizedStringResource(stringLiteral: m) }
    }
}

@available(macOS 13.0, *)
struct LedgeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CreateNewShelfIntent(),
                    phrases: ["Create new \(.applicationName) shelf", "Start a new \(.applicationName) shelf", "New \(.applicationName) shelf"],
                    shortTitle: "New Shelf", systemImageName: "tray")
        AppShortcut(intent: CreateClipboardShelfIntent(),
                    phrases: ["New \(.applicationName) shelf from clipboard", "Create shelf from clipboard in \(.applicationName)", "Clipboard to \(.applicationName) shelf"],
                    shortTitle: "Shelf from Clipboard", systemImageName: "doc.on.clipboard")
        AppShortcut(intent: ReopenLastShelfIntent(),
                    phrases: ["Open last \(.applicationName) shelf", "Reopen last \(.applicationName) shelf", "Restore last \(.applicationName) shelf"],
                    shortTitle: "Reopen Last Shelf", systemImageName: "arrow.uturn.backward")
        AppShortcut(intent: GetFilesFromShelfIntent(),
                    phrases: ["Get files from \(.applicationName) shelf", "Retrieve files from \(.applicationName)", "Fetch items from \(.applicationName) shelf"],
                    shortTitle: "Get Files", systemImageName: "doc.on.doc")
        AppShortcut(intent: AddFilesToShelfIntent(),
                    phrases: ["Add files to \(.applicationName)", "Add to \(.applicationName) shelf", "Add items to \(.applicationName)"],
                    shortTitle: "Add Files", systemImageName: "plus.rectangle.on.rectangle")
    }
}
