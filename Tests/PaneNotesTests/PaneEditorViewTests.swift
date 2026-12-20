import AppKit
import Testing
@testable import PaneNotes

/// The split editor itself, laid out in a window that is never shown.
@MainActor
@Suite("Split editor")
struct PaneEditorViewTests {
    static let size = NSSize(width: 800, height: 500)

    /// An editor inside an off-screen window, so its views get real sizes.
    /// Keep hold of the window for as long as the editor is in use.
    static func makeEditor(
        text: String = "",
        split: EditorSplit = .single,
        appearance: NSAppearance.Name = .aqua
    ) -> (editor: PaneEditorView, window: NSWindow) {
        _ = NSApplication.shared
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)

        let editor = PaneEditorView(frame: frame)
        window.contentView = editor
        editor.setText(text)
        editor.setSplit(split)
        editor.layoutSubtreeIfNeeded()
        return (editor, window)
    }

    static let longText = (1...400).map { "Line \($0)" }.joined(separator: "\n")

    /// Finishes laying out the text in every pane, as showing the editor on screen would.
    static func finishTextLayout(in editor: PaneEditorView) {
        for pane in editor.panes {
            if let container = pane.textView.textContainer {
                pane.textView.layoutManager?.ensureLayout(for: container)
            }
        }
    }

    @Test("An editor starts with one pane that fills it")
    func startsWithOnePane() {
        let (editor, window) = Self.makeEditor(text: "Short")
        defer { window.close() }

        #expect(editor.panes.count == 1)
        #expect(editor.textStorage.layoutManagers.count == 1)
        #expect(editor.panes[0].textView.string == "Short")
        #expect(abs(editor.panes[0].scrollView.frame.width - Self.size.width) <= 1)
        #expect(abs(editor.panes[0].scrollView.frame.height - Self.size.height) <= 1)
    }

    @Test("A short note still fills its pane, so a click below the text lands in it")
    func textViewFillsItsPane() {
        let (editor, window) = Self.makeEditor(text: "Short")
        defer { window.close() }

        let pane = editor.panes[0]
        #expect(pane.textView.frame.height >= pane.scrollView.contentSize.height - 1)
        #expect(abs(pane.textView.frame.width - pane.scrollView.contentSize.width) <= 1)
    }

    @Test("A short note does not make a small pane scroll")
    func shortNoteFitsASmallPane() {
        let (editor, window) = Self.makeEditor(text: "Short", split: .stacked)
        defer { window.close() }

        for pane in editor.panes {
            #expect(pane.scrollView.contentSize.height < 300)
            #expect(abs(pane.textView.frame.height - pane.scrollView.contentSize.height) <= 1)
        }
    }

    @Test("Typing in one pane shows up in the other")
    func panesShareTheText() {
        let (editor, window) = Self.makeEditor(text: "Hello", split: .sideBySide)
        defer { window.close() }
        #expect(editor.panes.count == 2)

        var reported: [String] = []
        editor.onTextChange = { reported.append($0) }

        editor.panes[1].textView.insertText(" world", replacementRange: NSRange(location: 5, length: 0))
        #expect(editor.panes[0].textView.string == "Hello world")
        #expect(editor.panes[1].textView.string == "Hello world")
        #expect(reported == ["Hello world"])

        editor.panes[0].textView.insertText("Oh, ", replacementRange: NSRange(location: 0, length: 0))
        #expect(editor.panes[1].textView.string == "Oh, Hello world")
        #expect(reported == ["Hello world", "Oh, Hello world"])
    }

    @Test("Each pane scrolls on its own")
    func panesScrollSeparately() {
        let (editor, window) = Self.makeEditor(text: Self.longText, split: .sideBySide)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        editor.panes[1].textView.scrollToEndOfDocument(nil)
        #expect(editor.panes[0].scrollView.contentView.bounds.origin.y == 0)
        #expect(editor.panes[1].scrollView.contentView.bounds.origin.y > 1000)
    }

    @Test("Each pane keeps its own selection")
    func panesSelectSeparately() {
        let (editor, window) = Self.makeEditor(text: "One two three", split: .stacked)
        defer { window.close() }

        editor.panes[0].textView.setSelectedRange(NSRange(location: 0, length: 3))
        editor.panes[1].textView.setSelectedRange(NSRange(location: 8, length: 5))
        #expect(editor.panes[0].textView.selectedRange() == NSRange(location: 0, length: 3))
        #expect(editor.panes[1].textView.selectedRange() == NSRange(location: 8, length: 5))
    }

    @Test("Side by side puts the panes next to each other, sharing the width")
    func sideBySideLayout() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .sideBySide)
        defer { window.close() }

        let first = editor.panes[0].scrollView.frame
        let second = editor.panes[1].scrollView.frame
        #expect(first.maxX <= second.minX)
        #expect(abs(first.width - second.width) <= 2)
        #expect(first.width > 300)
        #expect(abs(first.height - Self.size.height) <= 1)
        #expect(abs(second.height - Self.size.height) <= 1)
    }

    @Test("Top and bottom puts one pane above the other, sharing the height")
    func stackedLayout() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .stacked)
        defer { window.close() }

        let first = editor.panes[0].scrollView.frame
        let second = editor.panes[1].scrollView.frame
        #expect(first.maxY <= second.minY || second.maxY <= first.minY)
        #expect(abs(first.height - second.height) <= 2)
        #expect(first.height > 200)
        #expect(abs(first.width - Self.size.width) <= 1)
        #expect(abs(second.width - Self.size.width) <= 1)
    }

    @Test("The panes keep their proportions when the window is resized")
    func panesFollowTheWindowSize() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .sideBySide)
        defer { window.close() }

        window.setContentSize(NSSize(width: 1200, height: 700))
        editor.layoutSubtreeIfNeeded()
        let first = editor.panes[0].scrollView.frame
        let second = editor.panes[1].scrollView.frame
        #expect(abs(first.width - second.width) <= 2)
        #expect(first.width > 550)
        #expect(abs(first.height - 700) <= 1)
    }

    @Test("Switching between side by side and top and bottom keeps both panes")
    func changingDirection() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .sideBySide)
        defer { window.close() }

        editor.setSplit(.stacked)
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 2)
        #expect(editor.textStorage.layoutManagers.count == 2)
        let first = editor.panes[0].scrollView.frame
        let second = editor.panes[1].scrollView.frame
        #expect(abs(first.width - Self.size.width) <= 1)
        #expect(abs(first.height - second.height) <= 2)
    }

    @Test("Removing the split leaves one pane with all the text")
    func removingTheSplit() {
        let (editor, window) = Self.makeEditor(text: "Keep me", split: .stacked)
        defer { window.close() }

        editor.setSplit(.single)
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 1)
        #expect(editor.textStorage.layoutManagers.count == 1)
        #expect(editor.panes[0].textView.string == "Keep me")
        #expect(abs(editor.panes[0].scrollView.frame.height - Self.size.height) <= 1)

        // Splitting and joining again and again must not leave anything behind.
        for _ in 0..<20 {
            editor.setSplit(.sideBySide)
            editor.layoutSubtreeIfNeeded()
            editor.setSplit(.single)
            editor.layoutSubtreeIfNeeded()
        }
        #expect(editor.panes.count == 1)
        #expect(editor.textStorage.layoutManagers.count == 1)
        editor.panes[0].textView.insertText("!", replacementRange: NSRange(location: 7, length: 0))
        #expect(editor.textStorage.string == "Keep me!")
    }

    @Test("A new pane opens at the place the first pane is showing")
    func newPaneStartsWhereTheFirstIs() {
        let (editor, window) = Self.makeEditor(text: Self.longText)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        editor.panes[0].textView.scroll(NSPoint(x: 0, y: 3000))
        let firstOffset = editor.panes[0].scrollView.contentView.bounds.origin.y
        #expect(firstOffset > 2000)

        editor.setSplit(.sideBySide)
        editor.layoutSubtreeIfNeeded()
        let secondOffset = editor.panes[1].scrollView.contentView.bounds.origin.y
        #expect(abs(secondOffset - firstOffset) < 40)
    }

    @Test("Undo works from either pane")
    func undoFromEitherPane() {
        let (editor, window) = Self.makeEditor(text: "Start", split: .sideBySide)
        defer { window.close() }

        editor.panes[0].textView.insertText("!", replacementRange: NSRange(location: 5, length: 0))
        #expect(editor.textStorage.string == "Start!")

        var reported: [String] = []
        editor.onTextChange = { reported.append($0) }
        editor.panes[1].textView.undoManager?.undo()
        #expect(editor.textStorage.string == "Start")
        #expect(reported == ["Start"])
    }

    @Test("Showing the same text again does not disturb the editor")
    func settingTheSameTextIsANoOp() {
        let (editor, window) = Self.makeEditor(text: "Hello there")
        defer { window.close() }

        var reported: [String] = []
        editor.onTextChange = { reported.append($0) }
        editor.panes[0].textView.setSelectedRange(NSRange(location: 6, length: 5))

        editor.setText("Hello there")
        #expect(editor.panes[0].textView.selectedRange() == NSRange(location: 6, length: 5))

        editor.setText("Something else")
        #expect(editor.panes[0].textView.string == "Something else")
        #expect(editor.panes[0].textView.selectedRange() == NSRange(location: 0, length: 0))
        #expect(reported.isEmpty)
    }

    @Test("Typed text uses the editor font and the standard text colour")
    func typedTextKeepsTheStyle() throws {
        let (editor, window) = Self.makeEditor()
        defer { window.close() }

        editor.panes[0].textView.insertText("Typed", replacementRange: NSRange(location: 0, length: 0))
        let attributes = editor.textStorage.attributes(at: 0, effectiveRange: nil)
        let font = try #require(attributes[.font] as? NSFont)
        #expect(font.pointSize == CGFloat(EditorTextSize.standard))
        #expect(attributes[.foregroundColor] as? NSColor == NSColor.textColor)
    }

    // MARK: Text size

    /// The point size of the font at one place in the text, or nil if no font is set there.
    static func fontSize(in editor: PaneEditorView, at location: Int) -> CGFloat? {
        let font = editor.textStorage.attribute(.font, at: location, effectiveRange: nil) as? NSFont
        return font?.pointSize
    }

    @Test("Changing the text size restyles the whole note, and what is typed next")
    func textSizeAppliesToEverything() {
        let (editor, window) = Self.makeEditor(text: "Existing text", split: .sideBySide)
        defer { window.close() }

        var reported: [String] = []
        editor.onTextChange = { reported.append($0) }
        editor.setFontSize(22)

        #expect(editor.fontSize == 22)
        #expect(Self.fontSize(in: editor, at: 0) == 22)
        #expect(Self.fontSize(in: editor, at: editor.textStorage.length - 1) == 22)
        #expect(editor.textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == NSColor.textColor)

        // It is not an edit: nothing to save, and nothing to undo.
        #expect(reported.isEmpty)
        #expect(editor.textStorage.string == "Existing text")
        #expect(editor.panes[0].textView.undoManager?.canUndo == false)

        // Typing at the end, in either pane, carries on at the new size.
        for pane in editor.panes {
            let end = editor.textStorage.length
            pane.textView.setSelectedRange(NSRange(location: end, length: 0))
            pane.textView.insertText("!", replacementRange: pane.textView.selectedRange())
            #expect(Self.fontSize(in: editor, at: end) == 22)
        }
        #expect(editor.textStorage.string == "Existing text!!")
    }

    @Test("A new text size also applies to a note with nothing in it yet")
    func textSizeAppliesToAnEmptyNote() {
        let (editor, window) = Self.makeEditor()
        defer { window.close() }

        editor.setFontSize(20)
        editor.panes[0].textView.insertText("Typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(Self.fontSize(in: editor, at: 0) == 20)
    }

    @Test("The text size is kept when the editor shows different text, and in a new pane")
    func textSizeIsKept() {
        let (editor, window) = Self.makeEditor(text: "First")
        defer { window.close() }

        editor.setFontSize(18)
        editor.setText("Second")
        #expect(Self.fontSize(in: editor, at: 0) == 18)

        editor.setSplit(.stacked)
        editor.layoutSubtreeIfNeeded()
        let end = editor.textStorage.length
        editor.panes[1].textView.setSelectedRange(NSRange(location: end, length: 0))
        editor.panes[1].textView.insertText("!", replacementRange: editor.panes[1].textView.selectedRange())
        #expect(Self.fontSize(in: editor, at: end) == 18)
    }

    @Test("A long note scrolls exactly as far as its text goes, at any text size")
    func textViewHeightFollowsTextSize() throws {
        let (editor, window) = Self.makeEditor(text: Self.longText)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        let pane = editor.panes[0]
        let layoutManager = try #require(pane.textView.layoutManager)
        let container = try #require(pane.textView.textContainer)
        let insets = 2 * pane.textView.textContainerInset.height
        func textHeight() -> CGFloat {
            layoutManager.ensureLayout(for: container)
            return layoutManager.usedRect(for: container).height + insets
        }

        let standardHeight = pane.textView.frame.height
        #expect(abs(standardHeight - textHeight()) <= 2)

        editor.setFontSize(10)
        #expect(pane.textView.frame.height < standardHeight - 500)
        #expect(abs(pane.textView.frame.height - textHeight()) <= 2)

        editor.setFontSize(24)
        #expect(pane.textView.frame.height > standardHeight + 500)
        #expect(abs(pane.textView.frame.height - textHeight()) <= 2)
    }

    @Test("A short note still fills its pane after the text gets smaller")
    func shortNoteFillsItsPaneAtAnyTextSize() {
        let (editor, window) = Self.makeEditor(text: "Short", split: .stacked)
        defer { window.close() }

        for size in [CGFloat(10), 30, 14] {
            editor.setFontSize(size)
            editor.layoutSubtreeIfNeeded()
            for pane in editor.panes {
                #expect(abs(pane.textView.frame.height - pane.scrollView.contentSize.height) <= 1)
            }
        }
    }

    @Test("Each pane keeps its place in the note when the text size changes")
    func textSizeKeepsThePlace() {
        let (editor, window) = Self.makeEditor(text: Self.longText, split: .sideBySide)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        editor.panes[1].textView.scroll(NSPoint(x: 0, y: 3000))
        let place = editor.firstVisibleCharacter(in: editor.panes[1])
        #expect(place > 1000)

        // Each line of the long text is about nine characters, so this allows a line or two.
        for size in [CGFloat(20), 11, 14, 15, 16, 18] {
            editor.setFontSize(size)
            editor.layoutSubtreeIfNeeded()
            #expect(abs(editor.firstVisibleCharacter(in: editor.panes[1]) - place) <= 18)
            #expect(editor.firstVisibleCharacter(in: editor.panes[0]) == 0)
            #expect(editor.panes[0].scrollView.contentView.bounds.origin.y == 0)
        }
    }

    @Test("An editor with no size yet can be set up, as happens before it is first shown")
    func setUpBeforeItHasASize() {
        _ = NSApplication.shared
        let editor = PaneEditorView(frame: .zero)
        editor.setFontSize(20)
        editor.setText(Self.longText)
        editor.setSplit(.sideBySide)
        editor.setFontSize(12)
        editor.setSplit(.stacked)
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 2)

        editor.setSplit(.single)
        #expect(editor.panes.count == 1)
        #expect(editor.textStorage.string == Self.longText)
    }

    // MARK: Divider

    @Test("Neither pane can be dragged away to nothing")
    func panesKeepAMinimumSize() {
        for split in [EditorSplit.sideBySide, .stacked] {
            let (editor, window) = Self.makeEditor(text: "Some text", split: split)
            defer { window.close() }
            func length(of pane: EditorPane) -> CGFloat {
                split == .sideBySide ? pane.scrollView.frame.width : pane.scrollView.frame.height
            }

            editor.splitView.setPosition(0, ofDividerAt: 0)
            editor.layoutSubtreeIfNeeded()
            #expect(abs(length(of: editor.panes[0]) - PaneEditorView.minimumPaneLength) <= 1)

            editor.splitView.setPosition(10_000, ofDividerAt: 0)
            editor.layoutSubtreeIfNeeded()
            #expect(abs(length(of: editor.panes[1]) - PaneEditorView.minimumPaneLength) <= 1)
        }
    }

    @Test("A divider that was moved keeps its place, in proportion, when the window is resized")
    func movedDividerKeepsItsProportion() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .sideBySide)
        defer { window.close() }

        // A quarter of the way across, as if dragged there.
        editor.splitView.setPosition(200, ofDividerAt: 0)
        editor.layoutSubtreeIfNeeded()
        #expect(abs(editor.panes[0].scrollView.frame.width - 200) <= 1)

        window.setContentSize(NSSize(width: 1200, height: 500))
        editor.layoutSubtreeIfNeeded()
        #expect(abs(editor.panes[0].scrollView.frame.width - 300) <= 3)
    }

    // MARK: Insertion point

    @Test("Switching panes moves the insertion point to the other pane and back")
    func switchingPanes() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .sideBySide)
        defer { window.close() }

        editor.focus()
        #expect(window.firstResponder === editor.panes[0].textView)
        editor.switchPane()
        #expect(window.firstResponder === editor.panes[1].textView)
        editor.switchPane()
        #expect(window.firstResponder === editor.panes[0].textView)

        // From anywhere else in the window, it lands in the first pane.
        window.makeFirstResponder(nil)
        editor.switchPane()
        #expect(window.firstResponder === editor.panes[0].textView)
    }

    @Test("Removing the split keeps the insertion point in the editor")
    func removingTheSplitKeepsTheInsertionPoint() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .stacked)
        defer { window.close() }

        window.makeFirstResponder(editor.panes[1].textView)
        #expect(window.firstResponder === editor.panes[1].textView)
        editor.setSplit(.single)
        #expect(window.firstResponder === editor.panes[0].textView)
    }
}
