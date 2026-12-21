import AppKit
import SwiftUI
import Testing
@testable import PaneNotes

/// Where a pane is scrolled to after it is opened, resized or restyled.
///
/// When a text view changes size, AppKit scrolls it to keep a page of text in view, and
/// measures that page from the first line of text, not from the inset above it. That used to
/// leave a long note scrolled down by the text view's top inset: when a note was opened in two
/// panes, whenever the text rewrapped, and whenever a resize of the window ended. The app
/// starting counts as a resize too, because its window goes back to the size it had.
///
/// In these tests a split shows two long notes, one in each pane, unless a test says that
/// both panes show the same note.
@MainActor
@Suite("Where a pane is scrolled to")
struct EditorScrollPositionTests {
    static let shortLines = (1...150).map { "Line \($0)" }.joined(separator: "\n")
    static let paragraphs = (1...40).map { number in
        "Paragraph \(number): "
            + String(repeating: "a long sentence that wraps across the pane several times, ", count: 6)
    }.joined(separator: "\n\n")

    /// How far down each pane is scrolled. Zero is the very top.
    static func offsets(_ editor: PaneEditorView) -> [CGFloat] {
        editor.panes.map { $0.scrollView.contentView.bounds.origin.y }
    }

    static func findEditor(in view: NSView) -> PaneEditorView? {
        if let editor = view as? PaneEditorView {
            return editor
        }
        for subview in view.subviews {
            if let editor = findEditor(in: subview) {
                return editor
            }
        }
        return nil
    }

    /// Shows a `PaneEditor` in an off-screen window by way of SwiftUI, as the app does, so the
    /// editor is created with no size and gets its size afterwards.
    static func showThroughSwiftUI(
        text: String,
        split: TestArrangement,
        sameNote: Bool = false
    ) async throws -> (editor: PaneEditorView, window: NSWindow) {
        _ = NSApplication.shared
        let frame = NSRect(x: 0, y: 0, width: 642, height: 523)
        let window = NSWindow(
            contentRect: frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)

        let arrangement = PaneEditorViewTests.arrangement(
            PaneEditorViewTests.contents(text, split: split, sameNote: sameNote), split: split
        )
        let host = NSHostingView(rootView: PaneEditor(
            layout: arrangement.layout,
            contents: arrangement.contents,
            activePane: PaneEditorViewTests.paneIDs[0],
            fontSize: CGFloat(EditorTextSize.standard),
            focusesOnAppear: false,
            focusRequests: 0,
            onTextChange: { _, _ in },
            onActivePaneChange: { _ in }
        ))
        host.frame = frame
        window.contentView = host

        // Give SwiftUI a few turns of the run loop to put the editor in place and size it.
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        host.layoutSubtreeIfNeeded()

        let editor = try #require(findEditor(in: host), "the hosting view holds no PaneEditorView")
        return (editor, window)
    }

    @Test(
        "A long note opens at the very top of every pane",
        arguments: [TestArrangement.single, .sideBySide, .stacked], [false, true]
    )
    func opensAtTheTop(split: TestArrangement, wrapped: Bool) async throws {
        let text = wrapped ? Self.paragraphs : Self.shortLines
        let (editor, window) = try await Self.showThroughSwiftUI(text: text, split: split)
        defer { window.close() }

        #expect(editor.panes.count == (split == .single ? 1 : 2))
        #expect(editor.bounds.width > 600)
        let offsets = Self.offsets(editor)
        #expect(offsets.allSatisfy { $0 == 0 }, "scrolled to \(offsets)")

        // Still at the top once all the text is laid out, as it is when the window is on screen.
        PaneEditorViewTests.finishTextLayout(in: editor)
        editor.layoutSubtreeIfNeeded()
        for pane in editor.panes {
            // The note is long enough to scroll, so this is not at the top for lack of text.
            #expect(pane.textView.frame.height > pane.scrollView.contentSize.height + 100)
        }
        let settled = Self.offsets(editor)
        #expect(settled.allSatisfy { $0 == 0 }, "after layout, scrolled to \(settled)")
    }

    @Test(
        "The same long note in two panes opens at the very top of both",
        arguments: [TestArrangement.sideBySide, .stacked]
    )
    func sameNoteOpensAtTheTop(split: TestArrangement) async throws {
        let (editor, window) = try await Self.showThroughSwiftUI(
            text: Self.paragraphs, split: split, sameNote: true
        )
        defer { window.close() }

        #expect(editor.panes.count == 2)
        #expect(editor.panes[0].document === editor.panes[1].document)
        let offsets = Self.offsets(editor)
        #expect(offsets.allSatisfy { $0 == 0 }, "scrolled to \(offsets)")

        PaneEditorViewTests.finishTextLayout(in: editor)
        editor.layoutSubtreeIfNeeded()
        let settled = Self.offsets(editor)
        #expect(settled.allSatisfy { $0 == 0 }, "after layout, scrolled to \(settled)")
    }

    @Test(
        "Another long note shown in a pane opens at the very top",
        arguments: [TestArrangement.single, .sideBySide, .stacked]
    )
    func anotherNoteOpensAtTheTop(split: TestArrangement) {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.shortLines, split: split)
        defer { window.close() }

        PaneEditorViewTests.finishTextLayout(in: editor)
        // Scroll the first pane down its note, then show another long note in that pane.
        editor.panes[0].textView.scroll(NSPoint(x: 0, y: 1500))
        #expect(Self.offsets(editor)[0] == 1500)

        var contents = PaneEditorViewTests.contents(Self.shortLines, split: split)
        contents[0] = PaneContent(noteID: UUID(), text: Self.paragraphs, caption: "Another note")
        editor.show(contents, split: split)
        editor.layoutSubtreeIfNeeded()
        #expect(Self.offsets(editor)[0] == 0)

        PaneEditorViewTests.finishTextLayout(in: editor)
        editor.layoutSubtreeIfNeeded()
        let pane = editor.panes[0]
        #expect(pane.textView.frame.height > pane.scrollView.contentSize.height + 100)
        #expect(Self.offsets(editor)[0] == 0)
    }

    @Test(
        "A long note at the top stays at the top when its text rewraps",
        arguments: [TestArrangement.single, .sideBySide, .stacked]
    )
    func rewrappingKeepsTheTop(split: TestArrangement) {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.paragraphs, split: split)
        defer { window.close() }

        PaneEditorViewTests.finishTextLayout(in: editor)
        let start = Self.offsets(editor)
        #expect(start.allSatisfy { $0 == 0 }, "starts scrolled to \(start)")

        for width in [CGFloat(520), 1100, 800] {
            window.setContentSize(NSSize(width: width, height: 500))
            editor.layoutSubtreeIfNeeded()
            let offsets = Self.offsets(editor)
            #expect(offsets.allSatisfy { $0 == 0 }, "at width \(width), scrolled to \(offsets)")
        }
    }

    @Test(
        "A long note at the top stays at the top when the text size changes",
        arguments: [TestArrangement.single, .sideBySide, .stacked]
    )
    func textSizeKeepsTheTop(split: TestArrangement) {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.paragraphs, split: split)
        defer { window.close() }

        PaneEditorViewTests.finishTextLayout(in: editor)
        for size in [CGFloat(20), 11, 14, 28, 14] {
            editor.setFontSize(size)
            editor.layoutSubtreeIfNeeded()
            let offsets = Self.offsets(editor)
            #expect(offsets.allSatisfy { $0 == 0 }, "at text size \(size), scrolled to \(offsets)")
        }
    }

    @Test("A pane the person scrolled down stays down the note when the window is resized")
    func resizingKeepsAScrolledPane() {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.paragraphs, split: .sideBySide)
        defer { window.close() }

        PaneEditorViewTests.finishTextLayout(in: editor)
        // The insertion point is still at the start of the note, far out of view.
        editor.panes[1].textView.scroll(NSPoint(x: 0, y: 2500))
        #expect(Self.offsets(editor)[1] == 2500)

        for width in [CGFloat(520), 1100, 800] {
            window.setContentSize(NSSize(width: width, height: 500))
            editor.layoutSubtreeIfNeeded()
            let offsets = Self.offsets(editor)
            #expect(offsets[0] == 0, "at width \(width), the first pane is scrolled to \(offsets[0])")
            #expect(offsets[1] > 1200, "at width \(width), the second pane is scrolled to \(offsets[1])")
        }
    }

    @Test("Typing past the bottom of a pane still scrolls to follow the insertion point")
    func typingStillScrolls() {
        let text = (1...10).map { "Line \($0)" }.joined(separator: "\n")
        let (editor, window) = PaneEditorViewTests.makeEditor(text: text, split: .single)
        defer { window.close() }

        PaneEditorViewTests.finishTextLayout(in: editor)
        let pane = editor.panes[0]
        #expect(Self.offsets(editor) == [0])

        // Type at the end until the note is several times as tall as the pane.
        pane.textView.setSelectedRange(NSRange(location: pane.document.textStorage.length, length: 0))
        for number in 11...120 {
            pane.textView.insertText("\nLine \(number)", replacementRange: pane.textView.selectedRange())
            editor.layoutSubtreeIfNeeded()
        }
        PaneEditorViewTests.finishTextLayout(in: editor)
        editor.layoutSubtreeIfNeeded()

        // The pane has scrolled down, and the end of the text, where the typing is, is in view.
        let offset = Self.offsets(editor)[0]
        let visibleBottom = offset + pane.scrollView.contentSize.height
        #expect(offset > 500, "scrolled to \(offset)")
        #expect(visibleBottom >= pane.textView.frame.height - 40, "the end of the note is out of view")
    }

    @Test("A pane at the top stays there when AppKit gives it a content inset for a moment")
    func passingContentInsetKeepsTheTop() {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.paragraphs, split: .sideBySide)
        defer { window.close() }

        PaneEditorViewTests.finishTextLayout(in: editor)
        #expect(Self.offsets(editor) == [0, 0])

        // The inset arrives while the pane is at the top, and the text rewraps under it.
        for pane in editor.panes {
            pane.scrollView.automaticallyAdjustsContentInsets = false
            pane.scrollView.contentInsets.top = 16
            pane.textView.scroll(NSPoint.zero)
        }
        window.setContentSize(NSSize(width: 520, height: 500))
        editor.layoutSubtreeIfNeeded()

        // AppKit moves the text back up when the inset goes away.
        for pane in editor.panes {
            pane.scrollView.contentInsets.top = 0
        }
        editor.layoutSubtreeIfNeeded()
        let offsets = Self.offsets(editor)
        #expect(offsets == [0, 0], "scrolled to \(offsets)")
    }

    @Test(
        "A long note at the top stays at the top when a window resize ends",
        arguments: [TestArrangement.single, .sideBySide, .stacked]
    )
    func endOfLiveResizeKeepsTheTop(split: TestArrangement) {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.paragraphs, split: split)
        defer { window.close() }
        PaneEditorViewTests.finishTextLayout(in: editor)

        // AppKit does this when the person lets go of the window's edge, and also at launch,
        // when it puts the window back to the size it had.
        for pane in editor.panes {
            pane.textView.viewWillStartLiveResize()
        }
        window.setContentSize(NSSize(width: 1100, height: 700))
        editor.layoutSubtreeIfNeeded()
        for pane in editor.panes {
            pane.textView.viewDidEndLiveResize()
        }
        let offsets = Self.offsets(editor)
        #expect(offsets.allSatisfy { $0 == 0 }, "scrolled to \(offsets)")
    }

    @Test("Showing the first line of a long note shows the margin above it too")
    func firstLineComesWithItsMargin() {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.paragraphs, split: .sideBySide)
        defer { window.close() }
        PaneEditorViewTests.finishTextLayout(in: editor)

        let pane = editor.panes[0]
        pane.textView.scroll(NSPoint(x: 0, y: 2500))
        #expect(Self.offsets(editor)[0] == 2500)

        // Ask for a piece of the first line and nothing above it. (Asking for the start of the
        // note with scrollRangeToVisible would prove nothing: AppKit shows the margin for that.)
        let margin = pane.textView.textContainerOrigin.y
        #expect(margin > 0)
        pane.textView.scrollToVisible(NSRect(x: 8, y: margin, width: 20, height: 17))
        #expect(Self.offsets(editor)[0] == 0, "scrolled to \(Self.offsets(editor)[0])")
    }

    @Test("A pane down a long note stays there when asked to show the whole note")
    func showingTheWholeNoteKeepsAScrolledPane() {
        let (editor, window) = PaneEditorViewTests.makeEditor(text: Self.paragraphs, split: .sideBySide)
        defer { window.close() }
        PaneEditorViewTests.finishTextLayout(in: editor)

        let pane = editor.panes[0]
        pane.textView.scroll(NSPoint(x: 0, y: 2500))
        #expect(Self.offsets(editor)[0] == 2500)

        // All the text, from the first line to the last: far more than a page, and the pane
        // already shows a part of it.
        let margin = pane.textView.textContainerOrigin.y
        let wholeNote = NSRect(
            x: 0, y: margin, width: 100, height: pane.textView.frame.height - 2 * margin
        )
        #expect(margin > 0)
        #expect(wholeNote.maxY > 2500 + pane.scrollView.contentSize.height)
        pane.textView.scrollToVisible(wholeNote)
        #expect(Self.offsets(editor)[0] == 2500, "scrolled to \(Self.offsets(editor)[0])")
    }
}
