# Ledge

A drag-and-drop shelf for the Mac. Shake the cursor while dragging (or hold a modifier key, drop on the notch, or press ⌥⇧Space) and a small floating shelf appears. Drop files, text or links on it, go wherever you're going, and drag them back out. Shelves can also zip, resize, convert, OCR and rename what's on them.

```
./build.sh              # builds, signs, installs to /Applications (keeps the old copy as Ledge.app.prev)
NO_INSTALL=1 ./build.sh # build only, into build/Ledge.app
./install.sh --on-quit  # install the last finished build once Ledge quits
```

Needs macOS 14+ and the Xcode command-line tools. No Xcode project: `build.sh` compiles `Sources/` with swiftc for arm64 and x86_64, draws the icon with `icongen.swift`, and signs with the first Apple Development identity it finds.

## Download

Download [Ledge-1.0.dmg](https://github.com/jeremyones21-bot/ledge/releases/latest/download/Ledge-1.0.dmg), open it, and drag the app to Applications. It is signed with a Developer ID and notarized by Apple.

## How it works

- **Activation** (`DragMonitor.swift`): global mouse monitors (no Accessibility permission needed) watch for a left-button drag. A drag is told apart from moving a window by the drag pasteboard's change count moving after mouse-down. Shaking counts horizontal direction changes over a distance and time window set by the sensitivity. While a drag is on, a panel over the notch takes drops.
- **Shelves** (`Model.swift`, `ShelfManager.swift`, `ShelfWindow.swift`, `ShelfViews.swift`): each shelf is a non-activating `NSPanel` hosting SwiftUI. Drops are read by `PasteboardReader` (file URLs, file promises, image data, links, text). Drag-out, double-click and context menus go through a small AppKit view per item so several files can be dragged at once. Pinned and recent shelves are saved to `~/Library/Application Support/Ledge/shelves.json` with bookmarks.
- **Actions** (`Operations.swift`, `Panels.swift`, `Menus.swift`): each action has the original's identifier (`file_op_copy`, `img_convert`, …). Options open inside the shelf. Image work uses ImageIO and Core Graphics, PDFs PDFKit, OCR Vision, ZIP `/usr/bin/zip`.
- **Shortcuts** (`Hotkeys.swift`): global ones are Carbon hot keys; shelf ones are matched in the key shelf window.
- **Text** (`Strings.swift`): all UI text in one place.

## Gotchas

- If another shelf app uses the same global shortcuts (⌥⇧Space and friends), Ledge's clashing shortcuts fail to register and a shake can open two shelves. Quit the other app or change the shortcuts.
- `LEDGE_DEBUG=1 build/Ledge.app/Contents/MacOS/Ledge` turns on a test hook (`Debug.swift`) that drives shelves and renders them to PNG through a distributed notification. It's off otherwise.

## License

MIT
