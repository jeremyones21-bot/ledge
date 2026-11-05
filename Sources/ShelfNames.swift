import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Intelligent Shelf Names: "Ledge uses on-device intelligence only when files are added to a
/// shelf, giving it a more descriptive name if the files clearly belong together. Otherwise, it
/// keeps the standard name, such as "4 Images."" (preferences.intelligent-shelf-name.*).
/// Uses Apple's on-device Foundation Models; does nothing where they aren't available.
enum ShelfNames {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: PK.intelligentNames) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: PK.intelligentNames) }
    }

    static var isSupported: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Asks for a 1–4 word name for these items, or nothing if they don't clearly belong together.
    static func suggest(for items: [ShelfItem], into shelf: Shelf) {
        guard enabled, isSupported, items.count >= 2, shelf.customName == nil else { return }
        let names = items.prefix(20).map { $0.kind == .file ? ($0.url?.lastPathComponent ?? $0.name) : $0.name }
        let snapshot = items.map(\.id)
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            Task {
                do {
                    let session = LanguageModelSession(instructions: """
                        You name groups of files on a desktop shelf. Reply with a short title of one to four words, \
                        in title case, with no quotes or punctuation, describing what the files have in common \
                        (a project, trip, document set, or topic). If they don't clearly belong together, reply NONE.
                        """)
                    let reply = try await session.respond(to: "Files:\n" + names.joined(separator: "\n"))
                    let text = reply.content.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\"'.")))
                    guard !text.isEmpty, text.uppercased() != "NONE", text.count <= 40, text.split(separator: " ").count <= 5 else { return }
                    await MainActor.run {
                        // Only if the shelf still holds the same files and nobody named it meanwhile.
                        if shelf.items.map(\.id) == snapshot, shelf.customName == nil { shelf.suggestedName = text }
                    }
                } catch {}
            }
        }
        #endif
    }
}
