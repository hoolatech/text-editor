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

    static func sampleStore() -> NoteStore {
        let now = Date()
        return NoteStore(notes: [
            Note(text: sampleText, modified: now),
            Note(text: "Shopping list\nMilk\nEggs\nBread", modified: now.addingTimeInterval(-3_600)),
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
        let splits: [(String, EditorSplit)] = [
            ("single", .single), ("side-by-side", .sideBySide), ("top-and-bottom", .stacked),
        ]
        for (appearanceName, appearance) in appearances {
            for (splitName, split) in splits {
                let (editor, window) = PaneEditorViewTests.makeEditor(
                    text: Self.sampleText, split: split, appearance: appearance
                )
                defer { window.close() }

                PaneEditorViewTests.finishTextLayout(in: editor)
                if editor.panes.count == 2 {
                    // Show a different part of the note in the second pane.
                    editor.panes[1].textView.scrollToEndOfDocument(nil)
                }
                let url = try Snapshots.write(editor, named: "editor-\(splitName)-\(appearanceName)")
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                let size = try #require(attributes[.size] as? Int)
                #expect(size > 2_000)
            }
        }
    }

    @Test("The whole window: sidebar, toolbar and editor")
    func wholeWindow() async throws {
        _ = NSApplication.shared
        let store = Self.sampleStore()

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
        try Snapshots.write(content, named: "window-content")
        // The frame view also holds the title bar and toolbar. It may not draw off screen.
        if let frameView = content.superview {
            try Snapshots.write(frameView, named: "window-with-toolbar")
        }
    }
}
