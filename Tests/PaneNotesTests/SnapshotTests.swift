import AppKit
import SwiftUI
import Testing
@testable import PaneNotes

/// Where the picture tests write their PNG files.
///
/// These tests only run when the `PANENOTES_SNAPSHOT_DIR` environment variable names a
/// folder, for example: `PANENOTES_SNAPSHOT_DIR=build/snapshots Scripts/test.sh`
enum Snapshots {
    static var folder: URL? {
        guard let path = ProcessInfo.processInfo.environment["PANENOTES_SNAPSHOT_DIR"],
              !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Draws a view into a PNG file, without putting anything on screen.
    @MainActor
    @discardableResult
    static func write(_ view: NSView, named name: String) throws -> URL {
        let folder = try #require(Self.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))

        let url = folder.appendingPathComponent("\(name).png", isDirectory: false)
        try png.write(to: url)
        return url
    }
}

/// Pictures of the app for a visual check. They assert little; a person or Claude looks at the files.
@MainActor
@Suite("Pictures for a visual check", .enabled(if: Snapshots.folder != nil))
struct SnapshotTests {
    static let sampleText: String = {
        var lines = ["Trip to the coast", "Things to sort out before Friday.", "", "Packing"]
        lines += (1...60).map { "• Item \($0) on the packing list" }
        lines += ["", "Notes from the last trip"]
        lines += (1...60).map { "Day \($0): walked the cliff path and had lunch by the harbour." }
        return lines.joined(separator: "\n")
    }()

    static let shoppingList = "Shopping list\nMilk\nEggs\nBread"

    static func sampleStore() -> NoteStore {
        let now = Date()
        return NoteStore(notes: [
            Note(text: sampleText, modified: now),
            Note(text: shoppingList, modified: now.addingTimeInterval(-3_600)),
            Note(text: "Ideas\nA plain-text notes app with split panes", modified: now.addingTimeInterval(-3 * 86_400)),
            Note(text: "", modified: now.addingTimeInterval(-10 * 86_400)),
        ])
    }

    @Test("The notes list on its own")
    func notesList() async throws {
        _ = NSApplication.shared
        let store = Self.sampleStore()
        let hosting = NSHostingView(rootView: NoteListView().environment(store))
        let frame = NSRect(x: 0, y: 0, width: 260, height: 420)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        defer { window.close() }

        for _ in 0..<5 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
        }
        try Snapshots.write(hosting, named: "notes-list")
    }

    @Test("The editor split side by side and top and bottom, in light and dark")
    func editorPanes() throws {
        let appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
        let splits: [(String, TestArrangement)] = [
            ("single", .single), ("side-by-side", .sideBySide), ("top-and-bottom", .stacked),
        ]
        for (appearanceName, appearance) in appearances {
            for (splitName, split) in splits {
                // In a split, the second pane shows another, shorter note.
                let (editor, window) = PaneEditorViewTests.makeEditor(
                    text: Self.sampleText, split: split, secondText: Self.shoppingList, appearance: appearance
                )
                defer { window.close() }

                PaneEditorViewTests.finishTextLayout(in: editor)
                let url = try Snapshots.write(editor, named: "editor-\(splitName)-\(appearanceName)")
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                let size = try #require(attributes[.size] as? Int)
                #expect(size > 2_000)
            }
        }
    }

    @Test("The editor with large text")
    func largeText() throws {
        let (editor, window) = PaneEditorViewTests.makeEditor(
            text: Self.sampleText, split: .sideBySide, secondText: Self.shoppingList
        )
        defer { window.close() }

        PaneEditorViewTests.finishTextLayout(in: editor)
        editor.setFontSize(24)
        editor.layoutSubtreeIfNeeded()
        try Snapshots.write(editor, named: "editor-side-by-side-large-text")
    }

    @Test("The app icon, as macOS shows it for the built app")
    func appIcon() throws {
        _ = NSApplication.shared
        // Scripts/build-app.sh puts the app here. Without it there is nothing to draw.
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let app = root.appendingPathComponent("build/PaneNotes.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: app.path) else { return }

        let folder = try #require(Snapshots.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // The icon at four sizes on white, the way Finder and the Dock would draw it.
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 680, pixelsHigh: 560,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 680, height: 560).fill()
        icon.draw(in: NSRect(x: 24, y: 24, width: 512, height: 512))
        icon.draw(in: NSRect(x: 576, y: 472, width: 64, height: 64))
        icon.draw(in: NSRect(x: 576, y: 416, width: 32, height: 32))
        icon.draw(in: NSRect(x: 576, y: 376, width: 16, height: 16))
        NSGraphicsContext.restoreGraphicsState()

        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: folder.appendingPathComponent("app-icon-as-shown.png", isDirectory: false))
    }

    @Test("The whole window: sidebar, toolbar and editor")
    func wholeWindow() async throws {
        try await Self.writeWindowPictures(of: Self.sampleStore(), named: "window")
    }

    @Test("The whole window with a note in each of two panes, and then in three")
    func wholeWindowWithSeveralPanes() async throws {
        let store = Self.sampleStore()
        // The new pane opens empty. Then the shopping list is picked for it from the sidebar.
        store.splitActivePane(.sideBySide)
        try await Self.writeWindowPictures(of: store, named: "window-new-pane")

        let shoppingList = try #require(store.notes.first(where: { $0.text == Self.shoppingList }))
        store.select(shoppingList.id)
        try await Self.writeWindowPictures(of: store, named: "window-two-notes")

        // The pane on the right is split again, and the new pane underneath gets a third note.
        // The window that could say whether the pane has room for that has closed.
        store.roomToSplit = nil
        #expect(store.splitActivePane(.stacked))
        let ideas = try #require(store.notes.first(where: { $0.text.hasPrefix("Ideas") }))
        store.select(ideas.id)
        try await Self.writeWindowPictures(of: store, named: "window-three-notes")
    }

    @Test("The editor with panes split again and again, in light and dark")
    func nestedPanes() throws {
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.sampleText, appearance: appearance)
            defer { window.close() }

            // The first pane, with two panes one above the other on its right, and the
            // lower of those split side by side again.
            let panes = (0..<4).map { _ in Pane(noteID: UUID()) }
            let texts = [Self.sampleText, Self.shoppingList, "Ideas\nA plain-text notes app with split panes", ""]
            var contents: [Pane.ID: PaneContent] = [:]
            for (index, pane) in panes.enumerated() {
                contents[pane.id] = PaneContent(
                    noteID: pane.noteID ?? UUID(), text: texts[index], caption: "Pane \(index + 1)"
                )
            }
            let lower = PaneSplit(direction: .sideBySide, first: .pane(panes[2]), second: .pane(panes[3]))
            let right = PaneSplit(direction: .stacked, first: .pane(panes[1]), second: .split(lower))
            let layout = PaneLayout.split(
                PaneSplit(direction: .sideBySide, first: .pane(panes[0]), second: .split(right))
            )
            editor.show(layout, contents: contents, activePane: panes[3].id)
            editor.layoutSubtreeIfNeeded()
            PaneEditorViewTests.finishTextLayout(in: editor)
            #expect(editor.panes.count == 4)
            try Snapshots.write(editor, named: "editor-nested-\(name)")
        }
    }

    /// Draws the app's window for `store` into `<name>-content.png` and `<name>-with-toolbar.png`.
    static func writeWindowPictures(of store: NoteStore, named name: String) async throws {
        _ = NSApplication.shared

        let hosting = NSHostingController(rootView: ContentView().environment(store))
        hosting.sceneBridgingOptions = .all
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: 900, height: 600))
        defer { window.close() }

        // Give SwiftUI a few turns of the run loop to build the split view and toolbar.
        for _ in 0..<10 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
        }

        let content = try #require(window.contentView)
        try Snapshots.write(content, named: "\(name)-content")
        // The frame view also holds the title bar and toolbar. It may not draw off screen.
        if let frameView = content.superview {
            try Snapshots.write(frameView, named: "\(name)-with-toolbar")
        }
    }
}
