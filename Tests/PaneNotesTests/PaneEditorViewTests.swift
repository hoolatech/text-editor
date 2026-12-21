import AppKit
import Testing
@testable import PaneNotes

/// The editor's panes themselves, laid out in a window that is never shown.
@MainActor
@Suite("Editor panes")
struct PaneEditorViewTests {
    static let size = NSSize(width: 800, height: 500)

    /// The notes the test editors show.
    static let firstNote = UUID()
    static let secondNote = UUID()

    /// One change to a note that an editor reported.
    struct Change: Equatable {
        var note: Note.ID
        var text: String
    }

    /// What the panes show: `text` in the first pane and, in a split, a second note in the
    /// second pane. The second note holds `secondText`, or the same text as the first one.
    /// With `sameNote`, the second pane shows the first pane's note instead.
    static func contents(
        _ text: String,
        split: EditorSplit = .single,
        secondText: String? = nil,
        sameNote: Bool = false
    ) -> [PaneContent] {
        let first = PaneContent(noteID: firstNote, text: text, caption: "First caption")
        guard split != .single else { return [first] }
        if sameNote {
            return [first, first]
        }
        let second = PaneContent(noteID: secondNote, text: secondText ?? text, caption: "Second caption")
        return [first, second]
    }

    /// An editor inside an off-screen window, so its views get real sizes.
    /// Keep hold of the window for as long as the editor is in use.
    static func makeEditor(
        text: String = "",
        split: EditorSplit = .single,
        secondText: String? = nil,
        sameNote: Bool = false,
        appearance: NSAppearance.Name = .aqua
    ) -> (editor: PaneEditorView, window: NSWindow) {
        _ = NSApplication.shared
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)

        let editor = PaneEditorView(frame: frame)
        window.contentView = editor
        editor.show(contents(text, split: split, secondText: secondText, sameNote: sameNote), split: split)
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

    /// How far down a pane is scrolled. Zero is the very top.
    static func offset(of pane: PaneView) -> CGFloat {
        pane.scrollView.contentView.bounds.origin.y
    }

    // MARK: One pane

    @Test("An editor starts with one pane that fills it")
    func startsWithOnePane() {
        let (editor, window) = Self.makeEditor(text: "Short")
        defer { window.close() }

        #expect(editor.panes.count == 1)
        #expect(editor.split == .single)
        #expect(editor.panes[0].document.noteID == Self.firstNote)
        #expect(editor.panes[0].document.textStorage.layoutManagers.count == 1)
        #expect(editor.panes[0].textView.string == "Short")
        #expect(abs(editor.panes[0].frame.width - Self.size.width) <= 1)
        #expect(abs(editor.panes[0].frame.height - Self.size.height) <= 1)
    }

    @Test("A pane shows its caption in a strip above the text")
    func captionSitsAboveTheText() {
        let (editor, window) = Self.makeEditor(text: "Short", split: .sideBySide, secondText: "Other")
        defer { window.close() }

        #expect(editor.panes[0].captionLabel.stringValue == "First caption")
        #expect(editor.panes[1].captionLabel.stringValue == "Second caption")
        for pane in editor.panes {
            #expect(pane.captionLabel.frame.minY >= 0)
            #expect(pane.captionLabel.frame.maxY <= pane.scrollView.frame.minY)
            #expect(pane.captionLabel.frame.width > 300)
            #expect(pane.scrollView.frame.minY == PaneView.captionStripHeight)
            #expect(abs(pane.scrollView.frame.width - pane.bounds.width) <= 1)
            #expect(abs(pane.scrollView.frame.maxY - pane.bounds.height) <= 1)
        }

        // A new caption for the same note changes the label and nothing else.
        let textView = editor.panes[0].textView
        var contents = Self.contents("Short", split: .sideBySide, secondText: "Other")
        contents[0].caption = "Edited just now"
        editor.show(contents, split: .sideBySide)
        #expect(editor.panes[0].captionLabel.stringValue == "Edited just now")
        #expect(editor.panes[0].textView === textView)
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

    // MARK: Two panes, two notes

    @Test("A split shows a different note in each pane")
    func eachPaneHasItsOwnNote() {
        let (editor, window) = Self.makeEditor(text: "First note", split: .sideBySide, secondText: "Second note")
        defer { window.close() }

        #expect(editor.panes.count == 2)
        #expect(editor.split == .sideBySide)
        #expect(editor.panes[0].textView.string == "First note")
        #expect(editor.panes[1].textView.string == "Second note")
        #expect(editor.panes[0].document.noteID == Self.firstNote)
        #expect(editor.panes[1].document.noteID == Self.secondNote)
        #expect(editor.panes[0].document !== editor.panes[1].document)
        #expect(editor.panes[0].document.textStorage.layoutManagers.count == 1)
        #expect(editor.panes[1].document.textStorage.layoutManagers.count == 1)
    }

    @Test("Typing in one pane leaves the other pane's note alone")
    func typingStaysInItsPane() {
        let (editor, window) = Self.makeEditor(text: "First", split: .sideBySide, secondText: "Second")
        defer { window.close() }

        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }

        editor.panes[1].textView.insertText(" note", replacementRange: NSRange(location: 6, length: 0))
        #expect(editor.panes[0].textView.string == "First")
        #expect(editor.panes[1].textView.string == "Second note")
        #expect(reported == [Change(note: Self.secondNote, text: "Second note")])

        editor.panes[0].textView.insertText("The ", replacementRange: NSRange(location: 0, length: 0))
        #expect(editor.panes[0].textView.string == "The First")
        #expect(editor.panes[1].textView.string == "Second note")
        #expect(reported.last == Change(note: Self.firstNote, text: "The First"))
        #expect(reported.count == 2)
    }

    @Test("A new pane starts on its own empty note, and the first pane stays where it was")
    func newPaneStartsEmpty() {
        let (editor, window) = Self.makeEditor(text: Self.longText)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        let first = editor.panes[0]
        first.textView.scroll(NSPoint(x: 0, y: 3000))
        #expect(Self.offset(of: first) > 2000)

        editor.show(
            Self.contents(Self.longText, split: .sideBySide, secondText: ""),
            split: .sideBySide,
            activePane: 1
        )
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 2)
        #expect(editor.panes[0] === first)
        #expect(Self.offset(of: first) > 2000)
        #expect(first.textView.string == Self.longText)

        #expect(editor.panes[1].textView.string.isEmpty)
        #expect(Self.offset(of: editor.panes[1]) == 0)
        #expect(editor.activePane == 1)

        // Typing in the new pane goes into its note, and into no other.
        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }
        editor.panes[1].textView.insertText("New", replacementRange: NSRange(location: 0, length: 0))
        #expect(reported == [Change(note: Self.secondNote, text: "New")])
        #expect(first.textView.string == Self.longText)
    }

    @Test("Each pane scrolls on its own")
    func panesScrollSeparately() {
        let (editor, window) = Self.makeEditor(text: Self.longText, split: .sideBySide)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        editor.panes[1].textView.scrollToEndOfDocument(nil)
        #expect(Self.offset(of: editor.panes[0]) == 0)
        #expect(Self.offset(of: editor.panes[1]) > 1000)
    }

    @Test("Each note has its own undo history")
    func undoIsPerNote() {
        let (editor, window) = Self.makeEditor(text: "One", split: .sideBySide, secondText: "Two")
        defer { window.close() }

        editor.panes[0].textView.insertText("!", replacementRange: NSRange(location: 3, length: 0))
        editor.panes[1].textView.insertText("?", replacementRange: NSRange(location: 3, length: 0))
        #expect(editor.panes[0].textView.undoManager !== editor.panes[1].textView.undoManager)

        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }
        editor.panes[1].textView.undoManager?.undo()
        #expect(editor.panes[0].textView.string == "One!")
        #expect(editor.panes[1].textView.string == "Two")
        #expect(reported == [Change(note: Self.secondNote, text: "Two")])

        editor.panes[0].textView.undoManager?.undo()
        #expect(editor.panes[0].textView.string == "One")
        #expect(editor.panes[1].textView.string == "Two")
    }

    @Test("Showing another note in a pane starts at its top, and leaves the other pane alone")
    func showingAnotherNote() {
        let (editor, window) = Self.makeEditor(text: Self.longText, split: .sideBySide, secondText: Self.longText)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        editor.panes[0].textView.scroll(NSPoint(x: 0, y: 3000))
        editor.panes[0].textView.insertText("!", replacementRange: NSRange(location: 0, length: 0))
        editor.panes[1].textView.scroll(NSPoint(x: 0, y: 2000))
        let untouched = editor.panes[1].textView
        let firstPane = editor.panes[0]

        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }

        let third = PaneContent(noteID: UUID(), text: "Third note\nSecond line", caption: "Third caption")
        let second = Self.contents(Self.longText, split: .sideBySide)[1]
        editor.show([third, second], split: .sideBySide)
        editor.layoutSubtreeIfNeeded()

        #expect(editor.panes[0] === firstPane)
        #expect(firstPane.document.noteID == third.noteID)
        #expect(firstPane.textView.string == "Third note\nSecond line")
        #expect(firstPane.textView.selectedRange() == NSRange(location: 0, length: 0))
        #expect(Self.offset(of: firstPane) == 0)
        #expect(firstPane.captionLabel.stringValue == "Third caption")
        #expect(firstPane.document.textStorage.layoutManagers.count == 1)
        #expect(firstPane.subviews.count == 2)

        // Nothing from the last note can be undone into this one.
        firstPane.textView.undoManager?.undo()
        #expect(firstPane.textView.string == "Third note\nSecond line")

        #expect(editor.panes[1].textView === untouched)
        #expect(editor.panes[1].textView.string == Self.longText)
        #expect(Self.offset(of: editor.panes[1]) == 2000)
        #expect(reported.isEmpty)
    }

    @Test("Showing the same notes again does not disturb the editor")
    func showingTheSameNotesIsANoOp() {
        let (editor, window) = Self.makeEditor(text: "Hello there")
        defer { window.close() }

        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }
        let textView = editor.panes[0].textView
        textView.setSelectedRange(NSRange(location: 6, length: 5))

        editor.show(Self.contents("Hello there"), split: .single)
        #expect(editor.panes[0].textView === textView)
        #expect(textView.selectedRange() == NSRange(location: 6, length: 5))

        // The same note with other text in it was changed from outside the editor.
        editor.show(Self.contents("Something else"), split: .single)
        #expect(editor.panes[0].textView === textView)
        #expect(textView.string == "Something else")
        #expect(textView.selectedRange() == NSRange(location: 0, length: 0))
        #expect(reported.isEmpty)
    }

    @Test("Typed text uses the editor font and the standard text colour")
    func typedTextKeepsTheStyle() throws {
        let (editor, window) = Self.makeEditor()
        defer { window.close() }

        editor.panes[0].textView.insertText("Typed", replacementRange: NSRange(location: 0, length: 0))
        let attributes = editor.panes[0].document.textStorage.attributes(at: 0, effectiveRange: nil)
        let font = try #require(attributes[.font] as? NSFont)
        #expect(font.pointSize == CGFloat(EditorTextSize.standard))
        #expect(attributes[.foregroundColor] as? NSColor == NSColor.textColor)
    }

    // MARK: Two panes, one note

    @Test("Two panes that show the same note share its text")
    func sameNoteInBothPanes() {
        let (editor, window) = Self.makeEditor(text: "Hello", split: .sideBySide, sameNote: true)
        defer { window.close() }
        #expect(editor.panes.count == 2)
        #expect(editor.panes[0].document === editor.panes[1].document)
        #expect(editor.panes[0].document.textStorage.layoutManagers.count == 2)

        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }

        editor.panes[1].textView.insertText(" world", replacementRange: NSRange(location: 5, length: 0))
        #expect(editor.panes[0].textView.string == "Hello world")
        #expect(editor.panes[1].textView.string == "Hello world")
        #expect(reported == [Change(note: Self.firstNote, text: "Hello world")])

        editor.panes[0].textView.insertText("Oh, ", replacementRange: NSRange(location: 0, length: 0))
        #expect(editor.panes[1].textView.string == "Oh, Hello world")
        #expect(reported.map(\.text) == ["Hello world", "Oh, Hello world"])
    }

    @Test("Two panes on the same note keep their own selections")
    func panesSelectSeparately() {
        let (editor, window) = Self.makeEditor(text: "One two three", split: .stacked, sameNote: true)
        defer { window.close() }

        editor.panes[0].textView.setSelectedRange(NSRange(location: 0, length: 3))
        editor.panes[1].textView.setSelectedRange(NSRange(location: 8, length: 5))
        #expect(editor.panes[0].textView.selectedRange() == NSRange(location: 0, length: 3))
        #expect(editor.panes[1].textView.selectedRange() == NSRange(location: 8, length: 5))
    }

    @Test("Undo works from either pane when both show the same note")
    func undoFromEitherPane() {
        let (editor, window) = Self.makeEditor(text: "Start", split: .sideBySide, sameNote: true)
        defer { window.close() }

        editor.panes[0].textView.insertText("!", replacementRange: NSRange(location: 5, length: 0))
        #expect(editor.panes[1].textView.string == "Start!")

        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }
        editor.panes[1].textView.undoManager?.undo()
        #expect(editor.panes[0].textView.string == "Start")
        #expect(reported == [Change(note: Self.firstNote, text: "Start")])
    }

    @Test("When one of two panes on the same note moves on, the note's undo history starts again")
    func undoStartsAgainWhenAPaneMovesOn() {
        let (editor, window) = Self.makeEditor(text: "Start", split: .sideBySide, sameNote: true)
        defer { window.close() }

        // An edit made in the pane that is about to show another note.
        editor.panes[1].textView.insertText("!", replacementRange: NSRange(location: 5, length: 0))
        let first = PaneContent(noteID: Self.firstNote, text: "Start!", caption: "First caption")
        let other = PaneContent(noteID: Self.secondNote, text: "Other", caption: "Second caption")
        editor.show([first, other], split: .sideBySide)
        editor.layoutSubtreeIfNeeded()

        #expect(editor.panes[0].textView.string == "Start!")
        #expect(editor.panes[1].textView.string == "Other")
        #expect(editor.panes[0].document.textStorage.layoutManagers.count == 1)

        // That edit can no longer be undone, and undoing does no harm.
        editor.panes[0].textView.undoManager?.undo()
        #expect(editor.panes[0].textView.string == "Start!")
        #expect(editor.panes[1].textView.string == "Other")

        // New edits can be undone as usual.
        editor.panes[0].textView.insertText("?", replacementRange: NSRange(location: 6, length: 0))
        #expect(editor.panes[0].textView.string == "Start!?")
        editor.panes[0].textView.undoManager?.undo()
        #expect(editor.panes[0].textView.string == "Start!")
    }

    @Test("Closing one of two panes on the same note keeps the text, and undo still works afterwards")
    func closingAPaneOnTheSameNote() {
        let (editor, window) = Self.makeEditor(text: "Start", split: .stacked, sameNote: true)
        defer { window.close() }

        editor.panes[1].textView.insertText("!", replacementRange: NSRange(location: 5, length: 0))
        editor.show([PaneContent(noteID: Self.firstNote, text: "Start!", caption: "First caption")], split: .single)
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 1)
        #expect(editor.panes[0].textView.string == "Start!")
        #expect(editor.panes[0].document.textStorage.layoutManagers.count == 1)

        editor.panes[0].textView.undoManager?.undo()
        #expect(editor.panes[0].textView.string == "Start!")

        editor.panes[0].textView.insertText("?", replacementRange: NSRange(location: 6, length: 0))
        editor.panes[0].textView.undoManager?.undo()
        #expect(editor.panes[0].textView.string == "Start!")
    }

    // MARK: Arranging the panes

    @Test("Side by side puts the panes next to each other, sharing the width")
    func sideBySideLayout() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .sideBySide)
        defer { window.close() }

        let first = editor.panes[0].frame
        let second = editor.panes[1].frame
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

        let first = editor.panes[0].frame
        let second = editor.panes[1].frame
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
        let first = editor.panes[0].frame
        let second = editor.panes[1].frame
        #expect(abs(first.width - second.width) <= 2)
        #expect(first.width > 550)
        #expect(abs(first.height - 700) <= 1)
        #expect(abs(editor.panes[0].scrollView.frame.height - (700 - PaneView.captionStripHeight)) <= 1)
    }

    @Test("Switching between side by side and top and bottom keeps both panes and their notes")
    func changingDirection() {
        let (editor, window) = Self.makeEditor(text: "First note", split: .sideBySide, secondText: "Second note")
        defer { window.close() }

        let panes = editor.panes
        editor.show(
            Self.contents("First note", split: .stacked, secondText: "Second note"),
            split: .stacked
        )
        editor.layoutSubtreeIfNeeded()
        #expect(editor.split == .stacked)
        #expect(editor.panes.count == 2)
        #expect(editor.panes[0] === panes[0])
        #expect(editor.panes[1] === panes[1])
        #expect(editor.panes[0].textView.string == "First note")
        #expect(editor.panes[1].textView.string == "Second note")
        let first = editor.panes[0].frame
        let second = editor.panes[1].frame
        #expect(abs(first.width - Self.size.width) <= 1)
        #expect(abs(first.height - second.height) <= 2)
    }

    @Test("Going back to one pane keeps the pane whose note stays, as it was")
    func removingTheSplitKeepsThePaneThatStays() {
        let (editor, window) = Self.makeEditor(text: "First note", split: .stacked, secondText: Self.longText)
        defer { window.close() }

        Self.finishTextLayout(in: editor)
        let second = editor.panes[1]
        second.textView.scroll(NSPoint(x: 0, y: 2000))
        second.textView.setSelectedRange(NSRange(location: 40, length: 6))

        // The second pane's note is the one that stays.
        let staying = Self.contents("First note", split: .stacked, secondText: Self.longText)[1]
        editor.show([staying], split: .single)
        editor.layoutSubtreeIfNeeded()

        #expect(editor.split == .single)
        #expect(editor.panes.count == 1)
        #expect(editor.panes[0] === second)
        #expect(editor.activePane == 0)
        #expect(editor.splitView.arrangedSubviews.count == 1)
        #expect(second.textView.string == Self.longText)
        #expect(second.textView.selectedRange() == NSRange(location: 40, length: 6))
        #expect(Self.offset(of: second) > 1000)
        #expect(second.document.textStorage.layoutManagers.count == 1)
        #expect(abs(second.frame.height - Self.size.height) <= 1)
        #expect(abs(second.frame.width - Self.size.width) <= 1)
    }

    @Test("Splitting and joining again and again leaves nothing behind")
    func splittingAndJoiningRepeatedly() {
        let (editor, window) = Self.makeEditor(text: "Keep me", split: .stacked, secondText: "Other")
        defer { window.close() }

        let first = editor.panes[0]
        editor.show(Self.contents("Keep me"), split: .single)
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 1)
        #expect(editor.panes[0] === first)
        #expect(first.textView.string == "Keep me")
        #expect(abs(first.frame.height - Self.size.height) <= 1)

        for _ in 0..<20 {
            editor.show(
                Self.contents("Keep me", split: .sideBySide, secondText: ""),
                split: .sideBySide,
                activePane: 1
            )
            editor.layoutSubtreeIfNeeded()
            editor.show(Self.contents("Keep me"), split: .single)
            editor.layoutSubtreeIfNeeded()
        }
        #expect(editor.panes.count == 1)
        #expect(editor.panes[0] === first)
        #expect(editor.splitView.arrangedSubviews.count == 1)
        #expect(first.document.textStorage.layoutManagers.count == 1)
        first.textView.insertText("!", replacementRange: NSRange(location: 7, length: 0))
        #expect(first.textView.string == "Keep me!")
    }

    // MARK: Text size

    /// The point size of the font at one place in a pane's text, or nil if no font is set there.
    static func fontSize(in pane: PaneView, at location: Int) -> CGFloat? {
        let font = pane.document.textStorage.attribute(.font, at: location, effectiveRange: nil) as? NSFont
        return font?.pointSize
    }

    @Test("Changing the text size restyles every pane's note, and what is typed next")
    func textSizeAppliesToEverything() {
        let (editor, window) = Self.makeEditor(text: "Existing text", split: .sideBySide, secondText: "Other text")
        defer { window.close() }

        var reported: [Change] = []
        editor.onTextChange = { reported.append(Change(note: $0, text: $1)) }
        editor.setFontSize(22)
        #expect(editor.fontSize == 22)

        for pane in editor.panes {
            let textStorage = pane.document.textStorage
            #expect(Self.fontSize(in: pane, at: 0) == 22)
            #expect(Self.fontSize(in: pane, at: textStorage.length - 1) == 22)
            #expect(textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == NSColor.textColor)
            #expect(pane.textView.undoManager?.canUndo == false)
        }
        // It is not an edit: nothing to save, and nothing to undo.
        #expect(reported.isEmpty)
        #expect(editor.panes[0].textView.string == "Existing text")
        #expect(editor.panes[1].textView.string == "Other text")

        // Typing at the end, in either pane, carries on at the new size.
        for pane in editor.panes {
            let end = pane.document.textStorage.length
            pane.textView.setSelectedRange(NSRange(location: end, length: 0))
            pane.textView.insertText("!", replacementRange: pane.textView.selectedRange())
            #expect(Self.fontSize(in: pane, at: end) == 22)
        }
        #expect(editor.panes[0].textView.string == "Existing text!")
        #expect(editor.panes[1].textView.string == "Other text!")
    }

    @Test("Changing the text size restyles a note once when both panes show it")
    func textSizeAppliesToASharedNote() {
        let (editor, window) = Self.makeEditor(text: "Existing text", split: .sideBySide, sameNote: true)
        defer { window.close() }

        editor.setFontSize(22)
        #expect(Self.fontSize(in: editor.panes[0], at: 0) == 22)
        for pane in editor.panes {
            let end = pane.document.textStorage.length
            pane.textView.setSelectedRange(NSRange(location: end, length: 0))
            pane.textView.insertText("!", replacementRange: pane.textView.selectedRange())
            #expect(Self.fontSize(in: pane, at: end) == 22)
        }
        #expect(editor.panes[0].textView.string == "Existing text!!")
    }

    @Test("A new text size also applies to a note with nothing in it yet")
    func textSizeAppliesToAnEmptyNote() {
        let (editor, window) = Self.makeEditor()
        defer { window.close() }

        editor.setFontSize(20)
        editor.panes[0].textView.insertText("Typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(Self.fontSize(in: editor.panes[0], at: 0) == 20)
    }

    @Test("The text size is kept when a pane shows another note, and in a new pane")
    func textSizeIsKept() {
        let (editor, window) = Self.makeEditor(text: "First")
        defer { window.close() }

        editor.setFontSize(18)
        let another = PaneContent(noteID: UUID(), text: "Second", caption: "")
        editor.show([another], split: .single)
        #expect(editor.panes[0].textView.string == "Second")
        #expect(Self.fontSize(in: editor.panes[0], at: 0) == 18)

        let blank = PaneContent(noteID: UUID(), text: "", caption: "")
        editor.show([another, blank], split: .stacked, activePane: 1)
        editor.layoutSubtreeIfNeeded()
        editor.panes[1].textView.insertText("Typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(Self.fontSize(in: editor.panes[1], at: 0) == 18)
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

    @Test("Each pane keeps its place in its note when the text size changes")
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
            #expect(Self.offset(of: editor.panes[0]) == 0)
        }
    }

    @Test("An editor with no size yet can be set up, as happens before it is first shown")
    func setUpBeforeItHasASize() {
        _ = NSApplication.shared
        let editor = PaneEditorView(frame: .zero)
        editor.setFontSize(20)
        editor.show(Self.contents(Self.longText, split: .sideBySide), split: .sideBySide)
        editor.setFontSize(12)
        editor.show(Self.contents(Self.longText, split: .stacked), split: .stacked, activePane: 1)
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 2)
        #expect(editor.activePane == 1)

        editor.show(Self.contents(Self.longText), split: .single)
        #expect(editor.panes.count == 1)
        #expect(editor.panes[0].textView.string == Self.longText)
        #expect(editor.panes[0].document.noteID == Self.firstNote)
    }

    // MARK: Divider

    @Test("Neither pane can be dragged away to nothing")
    func panesKeepAMinimumSize() {
        for split in [EditorSplit.sideBySide, .stacked] {
            let (editor, window) = Self.makeEditor(text: "Some text", split: split)
            defer { window.close() }
            func length(of pane: PaneView) -> CGFloat {
                split == .sideBySide ? pane.frame.width : pane.frame.height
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
        #expect(abs(editor.panes[0].frame.width - 200) <= 1)

        window.setContentSize(NSSize(width: 1200, height: 500))
        editor.layoutSubtreeIfNeeded()
        #expect(abs(editor.panes[0].frame.width - 300) <= 3)

        // Showing the same notes again, as every edit does, leaves the divider where it is.
        editor.show(Self.contents("Some text", split: .sideBySide), split: .sideBySide)
        editor.layoutSubtreeIfNeeded()
        #expect(abs(editor.panes[0].frame.width - 300) <= 3)
    }

    // MARK: The pane the person is working in

    @Test("Moving the insertion point into a pane makes it the one being worked in")
    func movingIntoAPane() {
        let (editor, window) = Self.makeEditor(text: "First", split: .sideBySide, secondText: "Second")
        defer { window.close() }

        var reported: [Int] = []
        editor.onActivePaneChange = { reported.append($0) }
        #expect(editor.activePane == 0)

        window.makeFirstResponder(editor.panes[1].textView)
        #expect(editor.activePane == 1)
        #expect(reported == [1])

        // The caption of the pane being worked in stands out from the other.
        #expect(editor.panes[1].captionLabel.textColor == NSColor.secondaryLabelColor)
        #expect(editor.panes[0].captionLabel.textColor == NSColor.tertiaryLabelColor)

        // Leaving the editor changes nothing, and coming back to the same pane reports nothing.
        window.makeFirstResponder(nil)
        #expect(editor.activePane == 1)
        window.makeFirstResponder(editor.panes[1].textView)
        #expect(reported == [1])

        window.makeFirstResponder(editor.panes[0].textView)
        #expect(editor.activePane == 0)
        #expect(reported == [1, 0])
        #expect(editor.panes[0].captionLabel.textColor == NSColor.secondaryLabelColor)
        #expect(editor.panes[1].captionLabel.textColor == NSColor.tertiaryLabelColor)
    }

    @Test("With one pane, its caption is not dimmed")
    func singlePaneCaptionColour() {
        let (editor, window) = Self.makeEditor(text: "First", split: .stacked, secondText: "Second")
        defer { window.close() }

        window.makeFirstResponder(editor.panes[0].textView)
        #expect(editor.panes[1].captionLabel.textColor == NSColor.tertiaryLabelColor)

        let second = editor.panes[1]
        editor.show([Self.contents("First", split: .stacked, secondText: "Second")[1]], split: .single)
        #expect(editor.panes[0] === second)
        #expect(second.captionLabel.textColor == NSColor.secondaryLabelColor)
    }

    @Test("A request for the insertion point puts it in the pane being worked in")
    func focusGoesToTheActivePane() {
        let (editor, window) = Self.makeEditor(text: "First", split: .sideBySide, secondText: "Second")
        defer { window.close() }

        var reported: [Int] = []
        editor.onActivePaneChange = { reported.append($0) }

        editor.focus()
        #expect(window.firstResponder === editor.panes[0].textView)

        // The store says the person is in the second pane, as it does for a new pane.
        editor.show(
            Self.contents("First", split: .sideBySide, secondText: "Second"),
            split: .sideBySide,
            activePane: 1
        )
        #expect(editor.activePane == 1)
        editor.focus()
        #expect(window.firstResponder === editor.panes[1].textView)
        // The editor was told, so it has nothing to report back.
        #expect(reported.isEmpty)
    }

    @Test("Switching panes moves the insertion point to the other pane and back")
    func switchingPanes() {
        let (editor, window) = Self.makeEditor(text: "Some text", split: .sideBySide)
        defer { window.close() }

        var reported: [Int] = []
        editor.onActivePaneChange = { reported.append($0) }

        editor.focus()
        #expect(window.firstResponder === editor.panes[0].textView)
        editor.switchPane()
        #expect(window.firstResponder === editor.panes[1].textView)
        editor.switchPane()
        #expect(window.firstResponder === editor.panes[0].textView)
        #expect(reported == [1, 0])

        // From anywhere else in the window, it goes to the pane that was not being worked in.
        window.makeFirstResponder(nil)
        editor.switchPane()
        #expect(window.firstResponder === editor.panes[1].textView)
        #expect(reported == [1, 0, 1])
    }

    @Test("With one pane, switching panes puts the insertion point in it")
    func switchingPanesWithOnePane() {
        let (editor, window) = Self.makeEditor(text: "Some text")
        defer { window.close() }

        window.makeFirstResponder(nil)
        editor.switchPane()
        #expect(window.firstResponder === editor.panes[0].textView)
    }

    @Test("Going back to one pane keeps the insertion point in the editor")
    func removingTheSplitKeepsTheInsertionPoint() {
        let contents = Self.contents("First note", split: .stacked, secondText: "Second note")

        // The pane with the insertion point is the one that stays.
        do {
            let (editor, window) = Self.makeEditor(text: "First note", split: .stacked, secondText: "Second note")
            defer { window.close() }
            let second = editor.panes[1]
            window.makeFirstResponder(second.textView)
            #expect(editor.activePane == 1)

            editor.show([contents[1]], split: .single)
            #expect(editor.panes.count == 1)
            #expect(editor.panes[0] === second)
            #expect(window.firstResponder === second.textView)
        }

        // The pane with the insertion point is the one that goes.
        do {
            let (editor, window) = Self.makeEditor(text: "First note", split: .stacked, secondText: "Second note")
            defer { window.close() }
            let first = editor.panes[0]
            window.makeFirstResponder(editor.panes[1].textView)

            editor.show([contents[0]], split: .single)
            #expect(editor.panes.count == 1)
            #expect(editor.panes[0] === first)
            #expect(window.firstResponder === first.textView)
        }
    }

    @Test("A pane that shows another note keeps the insertion point")
    func showingAnotherNoteKeepsTheInsertionPoint() {
        let (editor, window) = Self.makeEditor(text: "First", split: .sideBySide, secondText: "Second")
        defer { window.close() }

        var reported: [Int] = []
        editor.onActivePaneChange = { reported.append($0) }
        window.makeFirstResponder(editor.panes[1].textView)
        #expect(reported == [1])

        let first = Self.contents("First", split: .sideBySide, secondText: "Second")[0]
        let blank = PaneContent(noteID: UUID(), text: "", caption: "")
        editor.show([first, blank], split: .sideBySide, activePane: 1)
        #expect(editor.panes[1].textView.string.isEmpty)
        #expect(window.firstResponder === editor.panes[1].textView)
        #expect(editor.activePane == 1)
        #expect(reported == [1])

        // Typing goes into the note the pane shows now.
        var changes: [Change] = []
        editor.onTextChange = { changes.append(Change(note: $0, text: $1)) }
        editor.panes[1].textView.insertText("Typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(changes == [Change(note: blank.noteID, text: "Typed")])
    }
}
