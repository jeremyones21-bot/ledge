import Foundation

enum L {
    static let app = "Ledge"

    // Menu bar menu (menu.item.*)
    static let newShelf = "New Shelf"
    static let newShelfFromClipboard = "New Shelf From Clipboard"
    static let restorePreviousShelf = "Restore Previous Shelf"
    static let pinnedShelves = "Pinned Shelves"
    static let recentShelves = "Recent Shelves"
    static let recentOpen = "Open"
    static let recentRemove = "Remove From List"
    static let recentRemoveTip = "Hold ⌥ to remove single shelve"
    static let clearRecentShelves = "Clear Recent Shelves"
    static let allShelves = "All Shelves"
    static let closeAllShelves = "Close All Shelves"
    static let settings = "Settings..."
    static let about = "About \(app)..."
    static let quit = "Quit"
    static func version(_ v: String) -> String { "Version \(v)" }
    static let restoreFailureTitle = "Could restore shelf" // sic, alert.recent-window-open-failure.message
    static let restoreFailureBody = "Failed to open because the files are moved, deleted or no longer accessible."

    // Shelf window
    static let dropFilesHere = "Drop files here"
    static let emptyShelf = "Empty shelf"
    static let restoreHover = "Restore previous shelf"
    static let closeTip = "Close the shelf (hold down Option to clear shelf content)"
    static let pinTip = "Pin or unpin the shelf"
    static let overflowTip = "Perform tasks with the files in the shelf"
    static let restoreTip = "Restore the files from the previously closed shelf"
    static let backTip = "Show the previous screen"
    static let gridTip = "Show files as icons"
    static let listTip = "Show files in a list"
    static let shelfSettingsTip = "Open shelf preferences"
    static let selected = "Selected:"
    static let calculatingSize = "Calculating size..."
    static let noContent = "No content"
    static let alreadyPresent = "One or more items is already present in the shelf"
    static let dragErrorGeneral = "The operation could not be performed"
    static func removedFromDisk(_ name: String) -> String { "'\(name)' has been removed from disk." }
    static func itemsRemovedFromDisk(_ n: Int) -> String { "\(n) items have been removed from disk." }
    static let lowDiskTitle = "Low disk space"

    // Customize (shelf-settings.*, shelf-settings-action-menu.*)
    static let customize = "Customize"
    static let shelfName = "Shelf name"
    static let indicatorColor = "Indicator color"
    static let alwaysShowIndicator = "Always show indicator"
    static let keepInOwnSpace = "Keep Shelf in own Space"
    static let shelfSettingsFooter = "These preferences apply only to this shelf."
    static let changeName = "Change Name..."
    static let indicatorColorMenu = "Indicator Color"
    static let alwaysShowIndicatorMenu = "Always Show Indicator"
    static let keepInOwnSpaceMenu = "Keep Shelf in Own Space"
    static let pinShelf = "Pin Shelf"
    static let unpinShelf = "Unpin Shelf"

    // Item and shelf actions (action.*)
    static let open = "Open"
    static let openWith = "Open With"
    static func openWithApp(_ a: String) -> String { "Open with \(a)" }
    static let quickLook = "Quick Look"
    static let showInFinder = "Show in Finder"
    static let revealInFinder = "Reveal in Finder"
    static func copyItem(_ name: String) -> String { "Copy \(name)" }
    static let renameFile = "Rename File..."
    static let removeFromShelf = "Remove From Shelf"
    static let showInNewShelf = "Show in New Shelf"
    static let moveToNewShelf = "Move to New Shelf"
    static let share = "Share"
    static let shareMore = "More"
    static let addFromClipboard = "Add From Clipboard"
    static let clearShelf = "Clear Shelf"
    static let dockToEdge = "Dock to Edge"
    static let allActions = "All Actions"
    static let actionFailedTitle = "Could not perform action"
    static let operationErrorTitle = "Could not perform the action"
    static let invalidInput = "The operation can not be performed with these files"
    static let searchPlaceholder = "Perform action..."
    static let recentlyUsed = "Recently used"
    static let suggested = "Suggested"
    static func copiedItems(_ n: Int) -> String { "Copied \(n) \(n == 1 ? "Item" : "Items") to Clipboard" }
    static func addedItems(_ n: Int) -> String { "Added \(n) \(n == 1 ? "Item" : "Items") from Clipboard" }

    // Double-click warnings (double-click-performer.*)
    static func openFilesTitle(_ n: Int) -> String { "You are about to open \(n) files" }
    static let openFilesBody = "Depending on the files, this might open multiple applications and could have performance impact. Do you want to proceed?"
    static let openFilesProceed = "Open files"
    static func revealFilesTitle(_ n: Int) -> String { "You are about to reveal \(n) files in Finder" }
    static let revealFilesBody = "Be aware that this might open multiple Finder windows. Do you want to proceed?"
    static let revealFilesProceed = "Reveal in Finder"

    // General
    static let cancel = "Cancel"
    static let `continue` = "Continue"
    static let ok = "OK"
    static let done = "Done"
    static let save = "Save"
    static let delete = "Delete"
    static let remove = "Remove"
    static let reset = "Reset"
    static let restoreDefaults = "Restore Defaults"
    static let manage = "Manage..."
    static let errorTitle = "The operation can't be completed"
    static let genericFailure = "The operation couldn’t be completed. Please try again."
    static let selectFolder = "Select Folder"
    static let chooseFolder = "Choose Folder..."
    static let new = "New"

    // Rename (filename-validation.*, rename-item.*)
    static let forbiddenCharacter = "The filename contains a character that cannot be used."
    static let nameTooLong = "The filename is too long."
    static let invalidName = "Enter a valid filename."
    static let fileExistsTitle = "File already exists"
    static let fileExistsBody = "A file with this name already exists. Choose a different name."
    static let moveFailedTitle = "Move failed"
    static let invalidNameTitle = "Invalid name"

    // Plurals (files-description.*)
    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    // Settings panes (preferences.*)
    static let settingsTitle = "Settings"
    static let paneGeneral = "General"
    static let paneInteraction = "Shelf Interaction"
    static let paneShortcuts = "Keyboard shortcuts"
    static let launchAtLogin = "Launch at login"
    static let launchAtLoginError = "Launch at login couldn't be enabled."
    static let launchAtLoginRecovery = "Try again, or add the app manually in System Settings → General → Login Items."
    static let launchAtLoginApproval = "\(app) has been added as a login item, but macOS requires you to approve it manually."
    static let openSystemSettings = "Open System Settings"
    static let showInMenuBar = "Show in menu bar"
    static let menuBarIcon = "Menu bar icon"
    static let showInDock = "Show in Dock"
    static let dockConfirmBody = "When show in Dock is enabled, invoking new shelves and adding content to shelves, while in full screen mode, will not work."
    static let dockConfirmButton = "Enable Show in Dock"
    static let activationTitle = "Shelf Activation"
    static let activationDescription = "Choose how to activate shelves using gestures, modifier keys, the notch, or keyboard shortcuts."
    static let shakeTitle = "Activate with shake gesture"
    static let shakeSubtitle = "Shake cursor while dragging."
    static let modifierTitle = "Activate with modifier key"
    static let modifierSubtitle = "Hold a modifier key while dragging."
    static let notchTitle = "Drop to notch"
    static let notchSubtitle = "Drag files to the MacBook notch."
    static let ignoredApplications = "Ignored applications"
    static let ignoredApplicationsDescription = "Manage applications that ignore the shake gesture."
    static let shelfLocationTitle = "Default shelf location"
    static let shelfLocationSubtitle = "For shelves created without the shaking the cursor." // sic
    static let inboundTitle = "Adding Files Behavior"
    static let inboundDescription = "Choose what happens when files are added using global shortcuts, integrations, or automations."
    static let inboundHelp = "These settings apply only when adding files through global keyboard shortcuts, the “Add to \(app)” Service menu, and similar integrations.\n\nShow in New Shelf\nCreates a new shelf every time.\n\nAdd to Visible Shelf\nAdds to the shelf that is on screen, or creates one.\n\nAdd to Last Active Shelf\nAdds to the shelf you used last, or creates one."
    static let advanced = "Advanced"
    static let applicationData = "Application data"
    static let applicationDataDescription = "Inspect and manage files created by \(app)"
    static let calculating = "Calculating..."
    static let clearFolder = "Clear Folder"
    static let revealTip = "Reveals files in Finder"
    static let tempFolderName = "Temporary Folder"
    static let tempFolderDescription = "The temporary folder contains files that were temporary created by \(app) to accommodate drag & drop from sources that only provide the raw data and not references to files on disk."
    static let outputFolderName = "Actions Output Folder"
    static let outputFolderDescription = "The actions output folder contains files that were created as a result of explicit file action performed such as image resize or PDF stitching."
    static let purgeTitle = "Recent Shelves"
    static let purgeBody = "\"Recent Shelves\" contains one or more files which are inside the temporary folder that is about to be purged. These items will be removed from the list."

    static let doubleClickFiles = "Double-click files"
    static let doubleClickEdge = "Double-click shelf edge"
    static let closeOnDragOut = "Close on drag out"
    static let closeOnDragOutHelp = "When you drag items out, macOS may move or copy them depending on the destination. By default, \(app) closes the shelf only after items are moved. Choose Always to close it after every drag, or Never to keep it open whenever possible."
    static let alwaysCopy = "Always copy items when dragging out"
    static let alwaysCopyHelp = "By default, macOS moves items when you drag them within the same volume, and copies them when you drag them to a different volume. Turn this on to always copy items."
    static let plainText = "Convert text to plain text"
    static let plainTextHelp = "Dragging text keeps its formatting by default. Turn on to convert dragged text to plain text."
    static let retract = "Retract after first drop"
    static let retractHelp = "After the initial file drop, the shelf moves aside to stay out of the way."
    static let snap = "Snap into place"
    static let snapHelp = "When enabled, shelves auto-snap and align after moving. Hold Command while dragging to disable snapping."
    static let colorLabels = "Use color to distinguish shelves"
    static let colorLabelsHelp = "Gives each open shelf a unique color for easy identification. Custom-named or colored shelves are excluded."
    static let autoCloseDetail = "Close detail view when clicking outside"
    static let autoCloseDetailHelp = "Closes the shelf detail view when you interact outside the shelf."
    static let takesFocus = "Shelf takes focus when shown"
    static let takesFocusHelp = "When turned on, the shelf becomes the active window and receives keyboard focus as soon as it appears.\n\nThis restores \(app)'s previous behavior. When turned off, your current app remains active, following macOS's default focus behavior."
    static let restrictSpace = "Restrict to current Space"
    static let restrictSpaceHelp = "Shelves appear in all Spaces by default. Turn on to limit new shelves to the current Space. Applies to new shelves and can be overridden for individual ones."
    static let favoriteActions = "Favorite File Actions"
    static let favoriteActionsSubtitle = "Choose your favorite file actions for the shelf action menu."
    static let favoriteActionsTitle = "Select Favorite File Actions"
    static let favoriteActionsDescription = "Favorite actions, if applicable for the files in the shelf, appear directly in the shelf action menu. You can select up to 5 favorite actions."

    // Keyboard shortcuts (keyboard-action-settings.*, keyboard-action-validator.*)
    static let shortcutsSubtitle = "Enable, disable, or assign new key combinations."
    static let shortcutsDescription = "To change a keyboard shortcut, click on the shortcut control and assign the new combination (press Esc ⎋ to cancel). To disable a keyboard shortcut, uncheck the checkbox."
    static let globalShortcuts = "Global Shortcuts"
    static let shelfShortcuts = "Shelf Shortcuts"
    static let shelfShortcutsDescription = "Shelf shortcuts work only when the shelf is selected. Click the shelf first to activate it, then use the keyboard shortcuts."
    static let cannotAssign = "Cannot Assign Shortcut"
    static func shortcutInUse(_ a: String) -> String { "You cannot enable this action because this keyboard shortcut is already in use by the action '\(a)'. " }
    static let inUseByApp = "This combination is already in use by a different keyboard shortcut in \(app). Try a different combination."
    static let inUseBySystem = "The recorded shortcut is already in use by the system. Try a different combination."
    static let invalidCombination = "The recorded shortcut is invalid. Shortcuts must include at least one of the following modifiers: \n\n• Command (⌘)\n• Control (⌃)\n• Option (⌥)\n\nThe Shift (⇪) key can be used, but only in combination with one of these modifiers."

    // Launch-at-login prompt (introduction.launch-at-login-dialog.*)
    static let loginPrompt = "Would you like to launch \(app) at login?"
    static let loginPromptInfo = "You can always change this option in \(app)'s settings."
    static let loginPromptYes = "Yes (Recommended)"
    static let loginPromptNo = "No"

    // Services
    static let serviceName = "Add to \(app)"
}
