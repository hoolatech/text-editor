import AppKit
import SwiftUI
import Testing
@testable import PaneNotes

/// An editor in a window that is never shown, whose panes a test names as it splits them.
///
/// It plays the part of the store: it keeps the arrangement and each note's text, and shows
/// them in the editor again after every change, the way the app's window does. The caption
/// of each pane is its name.
@MainActor
final class NamedPanes {
    let editor: PaneEditorView
    let window: NSWindow
    private(set) var layout: PaneLayout
    private(set) var contents: [Pane.ID: PaneContent] = [:]
    private var ids: [String: Pane.ID] = [:]

    /// An editor with one pane.
    init(_ name: String, text: String = "", noteID: Note.ID = UUID()) {
        (editor, window) = NestedPaneTests.makeEditor()

        let pane = Pane(noteID: noteID)
        layout = .pane(pane)
        ids[name] = pane.id
        contents[pane.id] = PaneContent(noteID: noteID, text: text, caption: name)

        editor.onTextChange = { [weak self] noteID, text in
            self?.noteChanged(noteID, to: text)
        }
        show()
    }

    /// Keeps a note's text, as the store does when the person types.
    private func noteChanged(_ noteID: Note.ID, to text: String) {
        for (id, content) in contents where content.noteID == noteID {
            contents[id]?.text = text
        }
    }

    /// The pane a test calls `name`. A name that no pane has gives an id that no pane has.
    func id(_ name: String) -> Pane.ID {
        ids[name] ?? UUID()
    }

    /// The view of the pane a test calls `name`.
    func pane(_ name: String) throws -> PaneView {
        try #require(editor.paneView(for: id(name)), "the editor has no pane called \(name)")
    }

    /// Where a pane is in the editor, measured from the editor's top left corner.
    func frame(of name: String) throws -> NSRect {
        let view = try pane(name)
        return NestedPaneTests.frame(of: view, in: editor)
    }

    /// The split view that a pane is one half of.
    func splitView(around name: String) throws -> PaneSplitView {
        let view = try pane(name)
        return try #require(view.superview as? PaneSplitView, "the pane called \(name) is not half of a split")
    }

    /// The names of the panes, in the order the editor has them.
    var names: [String] {
        editor.panes.map(\.captionLabel.stringValue)
    }

    /// Splits a pane the way the store does: the pane becomes the first half, and a new
    /// pane called `newName` the second.
    /// - Parameter active: The pane the person is working in afterwards. With none, the
    ///   editor keeps the one it had.
    func split(
        _ name: String,
        _ direction: SplitDirection,
        adding newName: String,
        text: String = "",
        noteID: Note.ID = UUID(),
        active: String? = nil
    ) {
        let pane = Pane(noteID: noteID)
        layout = layout.splitting(id(name), direction, adding: pane)
        ids[newName] = pane.id
        contents[pane.id] = PaneContent(noteID: noteID, text: text, caption: newName)
        show(active: active)
    }

    /// Closes a pane the way the store does: the other half of its split takes over the space.
    func close(_ name: String, active: String? = nil) {
        let closed = id(name)
        guard let removed = layout.removing(closed) else { return }
        layout = removed.layout
        contents[closed] = nil
        ids[name] = nil
        show(active: active)
    }

    /// Shows the arrangement as it stands, and lays the editor out.
    func show(active: String? = nil) {
        let activePane = active.map { id($0) }
        editor.show(layout, contents: contents, activePane: activePane)
        editor.layoutSubtreeIfNeeded()
    }

    /// Finishes laying out the text in every pane, as showing the editor on screen would.
    func settle() {
        PaneEditorViewTests.finishTextLayout(in: editor)
        editor.layoutSubtreeIfNeeded()
    }
}

/// Panes that are split more than once: any pane can be split again, either way, and the
/// panes around it stay as they are.
@MainActor
@Suite("Panes split more than once")
struct NestedPaneTests {
    static let size = NSSize(width: 900, height: 600)

    /// An editor of the usual size inside an off-screen window, with the one empty pane it
    /// starts with. Keep hold of the window for as long as the editor is in use.
    static func makeEditor() -> (editor: PaneEditorView, window: NSWindow) {
        _ = NSApplication.shared
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)

        let editor = PaneEditorView(frame: frame)
        window.contentView = editor
        editor.layoutSubtreeIfNeeded()
        return (editor, window)
    }

    /// Where a pane is in its editor, measured from the editor's top left corner.
    static func frame(of pane: PaneView, in editor: PaneEditorView) -> NSRect {
        let rect = pane.convert(pane.bounds, to: editor)
        return NSRect(x: rect.minX, y: editor.bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// True when two rectangles are the same to within a point.
    static func isClose(_ one: NSRect, _ other: NSRect) -> Bool {
        abs(one.minX - other.minX) <= 1 && abs(one.minY - other.minY) <= 1
            && abs(one.maxX - other.maxX) <= 1 && abs(one.maxY - other.maxY) <= 1
    }

    /// Shows a store's panes in an editor, the way the app's window does after every change.
    static func show(_ store: NoteStore, in editor: PaneEditorView) {
        var contents: [Pane.ID: PaneContent] = [:]
        for pane in store.panes {
            guard let note = pane.noteID.flatMap({ store.note(id: $0) }) else { continue }
            contents[pane.id] = PaneContent(noteID: note.id, text: note.text, caption: note.title)
        }
        editor.show(store.paneLayout, contents: contents, activePane: store.activePaneID)
        editor.layoutSubtreeIfNeeded()
    }

    // MARK: Splitting

    @Test("A pane can be split again, either way, and the two halves share its space")
    func splittingAgain() throws {
        let panes = NamedPanes("A")
        defer { panes.window.close() }

        // A, with B on its right, and then C under B.
        panes.split("A", .sideBySide, adding: "B")
        panes.split("B", .stacked, adding: "C")
        #expect(panes.names == ["A", "B", "C"])

        var a = try panes.frame(of: "A")
        let b = try panes.frame(of: "B")
        let c = try panes.frame(of: "C")
        // A keeps the left half, from top to bottom.
        #expect(abs(a.minX) <= 1)
        #expect(abs(a.width - 450) <= 1)
        #expect(abs(a.minY) <= 1)
        #expect(abs(a.height - 600) <= 1)
        // B and C share the right half, with B above C.
        #expect(abs(b.minX - 451) <= 1)
        #expect(abs(b.maxX - 900) <= 1)
        #expect(abs(b.minY) <= 1)
        #expect(abs(c.minX - b.minX) <= 1)
        #expect(abs(c.width - b.width) <= 1)
        #expect(c.minY >= b.maxY)
        #expect(c.minY - b.maxY <= 2)
        #expect(abs(c.maxY - 600) <= 1)
        #expect(abs(b.height - c.height) <= 2)

        // D under A, and then E on the right of D. B and C do not move.
        panes.split("A", .stacked, adding: "D")
        panes.split("D", .sideBySide, adding: "E")
        #expect(panes.names == ["A", "D", "E", "B", "C"])
        let bAfter = try panes.frame(of: "B")
        let cAfter = try panes.frame(of: "C")
        #expect(Self.isClose(bAfter, b), "B went from \(b) to \(bAfter)")
        #expect(Self.isClose(cAfter, c), "C went from \(c) to \(cAfter)")

        a = try panes.frame(of: "A")
        let d = try panes.frame(of: "D")
        let e = try panes.frame(of: "E")
        #expect(abs(a.width - 450) <= 1)
        #expect(abs(a.height - 300) <= 1)
        #expect(d.minY >= a.maxY)
        #expect(abs(d.minX) <= 1)
        #expect(abs(d.maxY - 600) <= 1)
        #expect(abs(e.minY - d.minY) <= 1)
        #expect(e.minX >= d.maxX)
        #expect(abs(e.maxX - 450) <= 1)
        #expect(abs(d.width - e.width) <= 2)
    }

    @Test("Splitting a pane leaves the other panes, and the dividers between them, as they are")
    func splittingLeavesTheOthersAlone() throws {
        let panes = NamedPanes("A", text: "First note")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: PaneEditorViewTests.longText)
        let a = try panes.pane("A")
        let b = try panes.pane("B")
        let outer = try panes.splitView(around: "A")

        // The divider is a third of the way across, as if dragged there.
        outer.setPosition(300, ofDividerAt: 0)
        panes.editor.layoutSubtreeIfNeeded()
        #expect(abs(a.frame.width - 300) <= 1)

        // Something is typed in B. Then B is scrolled down its note, with some text selected.
        b.textView.insertText("Typed. ", replacementRange: NSRange(location: 0, length: 0))
        panes.settle()
        b.textView.scroll(NSPoint(x: 0, y: 2000))
        b.textView.setSelectedRange(NSRange(location: 40, length: 6))
        let place = PaneEditorViewTests.offset(of: b)
        #expect(place > 1500)
        let textViewOfA = a.textView
        let textViewOfB = b.textView

        // B is split, with C underneath.
        panes.split("B", .stacked, adding: "C")
        #expect(panes.names == ["A", "B", "C"])
        let aAfter = try panes.pane("A")
        let bAfter = try panes.pane("B")
        #expect(aAfter === a)
        #expect(bAfter === b)
        #expect(a.textView === textViewOfA)
        #expect(b.textView === textViewOfB)

        // The divider between A and the rest has not moved.
        #expect(a.superview === outer)
        #expect(abs(a.frame.width - 300) <= 1)
        let bFrame = try panes.frame(of: "B")
        #expect(abs(bFrame.minX - 301) <= 1)
        #expect(abs(bFrame.maxX - 900) <= 1)
        #expect(abs(bFrame.height - 300) <= 1)

        // B is where it was in its note, with the same text selected.
        #expect(abs(PaneEditorViewTests.offset(of: b) - place) <= 20)
        #expect(b.textView.selectedRange() == NSRange(location: 40, length: 6))
        #expect(b.textView.string == "Typed. " + PaneEditorViewTests.longText)

        // And what was typed in B before can still be undone.
        b.textView.undoManager?.undo()
        #expect(b.textView.string == PaneEditorViewTests.longText)

        // The new pane is empty, at the top, and under B.
        let c = try panes.pane("C")
        #expect(c.textView.string.isEmpty)
        #expect(PaneEditorViewTests.offset(of: c) == 0)
        #expect(c.superview === b.superview)
        #expect(c.superview !== outer)
    }

    @Test("Panes arranged before the editor has a size share the space once it has one")
    func arrangedBeforeItHasASize() {
        _ = NSApplication.shared
        // Four panes: the first, with the second on its right above the third and fourth,
        // which are side by side. Each one is on a long note.
        let panes = (0..<4).map { _ in Pane(noteID: UUID()) }
        var layout = PaneLayout.pane(panes[0])
        layout = layout.splitting(panes[0].id, .sideBySide, adding: panes[1])
        layout = layout.splitting(panes[1].id, .stacked, adding: panes[2])
        layout = layout.splitting(panes[2].id, .sideBySide, adding: panes[3])
        var contents: [Pane.ID: PaneContent] = [:]
        for (index, pane) in panes.enumerated() {
            contents[pane.id] = PaneContent(
                noteID: pane.noteID ?? UUID(), text: PaneEditorViewTests.longText, caption: "Pane \(index + 1)"
            )
        }

        // As at launch: the editor is set up with no size, and only then goes into the window.
        let editor = PaneEditorView(frame: .zero)
        editor.show(layout, contents: contents, activePane: panes[0].id)
        editor.layoutSubtreeIfNeeded()
        #expect(editor.panes.count == 4)

        let frame = NSRect(origin: .zero, size: Self.size)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = editor
        editor.layoutSubtreeIfNeeded()
        PaneEditorViewTests.finishTextLayout(in: editor)
        editor.layoutSubtreeIfNeeded()

        let frames = editor.panes.map { Self.frame(of: $0, in: editor) }
        #expect(abs(frames[0].width - 450) <= 1)
        #expect(abs(frames[0].height - 600) <= 1)
        #expect(abs(frames[1].minX - 451) <= 1)
        #expect(abs(frames[1].width - 449) <= 1)
        #expect(abs(frames[1].height - 300) <= 1)
        #expect(abs(frames[2].minY - 301) <= 1)
        #expect(abs(frames[2].height - 299) <= 1)
        #expect(abs(frames[3].height - 299) <= 1)
        #expect(abs(frames[2].width - frames[3].width) <= 2)
        #expect(abs(frames[3].maxX - 900) <= 1)

        // Every pane opens at the very top of its note.
        let offsets = editor.panes.map { PaneEditorViewTests.offset(of: $0) }
        #expect(offsets == [0, 0, 0, 0])
        #expect(editor.activePaneID == panes[0].id)
    }

    // MARK: Closing

    @Test("Closing a pane gives its space to the other half of its split")
    func closingGivesTheSpaceBack() throws {
        let panes = NamedPanes("A", text: "First note")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: PaneEditorViewTests.longText)
        panes.split("B", .stacked, adding: "C", text: "Third note")
        let a = try panes.pane("A")
        let b = try panes.pane("B")
        let outer = panes.editor.splitView
        outer.setPosition(300, ofDividerAt: 0)
        panes.editor.layoutSubtreeIfNeeded()

        panes.settle()
        b.textView.scroll(NSPoint(x: 0, y: 2000))
        b.textView.setSelectedRange(NSRange(location: 40, length: 6))
        let place = PaneEditorViewTests.offset(of: b)
        let inner = try panes.splitView(around: "B")
        #expect(inner !== outer)

        // C is closed. B has the right side to itself again, and nothing else has moved.
        panes.close("C")
        #expect(panes.names == ["A", "B"])
        let bAfter = try panes.pane("B")
        #expect(bAfter === b)
        #expect(b.superview === outer)
        #expect(inner.superview == nil)
        #expect(outer.arrangedSubviews.count == 2)
        #expect(abs(a.frame.width - 300) <= 1)
        let bFrame = try panes.frame(of: "B")
        #expect(Self.isClose(bFrame, NSRect(x: 301, y: 0, width: 599, height: 600)), "B is at \(bFrame)")
        #expect(abs(PaneEditorViewTests.offset(of: b) - place) <= 20)
        #expect(b.textView.selectedRange() == NSRange(location: 40, length: 6))
        #expect(b.textView.string == PaneEditorViewTests.longText)
    }

    @Test("Closing the upper pane of two leaves the lower one in its place")
    func closingTheFirstHalf() throws {
        let panes = NamedPanes("A", text: "First note")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: "Second note")
        panes.split("B", .stacked, adding: "C", text: "Third note")
        let c = try panes.pane("C")

        panes.close("B")
        #expect(panes.names == ["A", "C"])
        let cAfter = try panes.pane("C")
        #expect(cAfter === c)
        #expect(c.textView.string == "Third note")
        let aFrame = try panes.frame(of: "A")
        let cFrame = try panes.frame(of: "C")
        #expect(Self.isClose(aFrame, NSRect(x: 0, y: 0, width: 450, height: 600)), "A is at \(aFrame)")
        #expect(Self.isClose(cFrame, NSRect(x: 451, y: 0, width: 449, height: 600)), "C is at \(cFrame)")
    }

    @Test("Closing a pane beside a split lets that split take its place, as it was")
    func closingBesideASplit() throws {
        let panes = NamedPanes("A", text: "First note")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: "Second note")
        panes.split("B", .stacked, adding: "C", text: "Third note")
        let b = try panes.pane("B")
        let c = try panes.pane("C")
        let inner = try panes.splitView(around: "B")

        // The divider between B and C is a third of the way down, as if dragged there.
        inner.setPosition(200, ofDividerAt: 0)
        panes.editor.layoutSubtreeIfNeeded()
        #expect(abs(b.frame.height - 200) <= 1)

        panes.close("A")
        #expect(panes.names == ["B", "C"])
        let bAfter = try panes.pane("B")
        let cAfter = try panes.pane("C")
        #expect(bAfter === b)
        #expect(cAfter === c)
        // The split of B and C fills the editor now, with its divider where it was.
        #expect(panes.editor.subviews.count == 1)
        #expect(panes.editor.subviews.first === inner)
        let bFrame = try panes.frame(of: "B")
        let cFrame = try panes.frame(of: "C")
        #expect(Self.isClose(bFrame, NSRect(x: 0, y: 0, width: 900, height: 200)), "B is at \(bFrame)")
        #expect(Self.isClose(cFrame, NSRect(x: 0, y: 201, width: 900, height: 399)), "C is at \(cFrame)")
        #expect(b.textView.string == "Second note")
        #expect(c.textView.string == "Third note")
    }

    @Test("Six panes each get a share of the editor, and closing them leaves nothing behind")
    func manyPanes() throws {
        let panes = NamedPanes("A", text: "A text")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: "B text")
        panes.split("B", .stacked, adding: "C", text: "C text")
        panes.split("A", .stacked, adding: "D", text: "D text")
        panes.split("C", .sideBySide, adding: "E", text: "E text")
        panes.split("D", .sideBySide, adding: "F", text: "F text")

        // On the left, A above D and F. On the right, B above C and E.
        #expect(panes.names == ["A", "D", "F", "B", "C", "E"])
        let texts = panes.editor.panes.map(\.textView.string)
        #expect(texts == ["A text", "D text", "F text", "B text", "C text", "E text"])

        // Every pane has a real share of the editor, and no two overlap.
        let whole = NSRect(origin: .zero, size: Self.size)
        let frames = try panes.names.map { try panes.frame(of: $0) }
        for frame in frames {
            #expect(frame.width > 200)
            #expect(frame.height > 250)
            #expect(whole.insetBy(dx: -1, dy: -1).contains(frame))
        }
        for (index, frame) in frames.enumerated() {
            for other in frames[(index + 1)...] {
                #expect(!frame.insetBy(dx: 1, dy: 1).intersects(other.insetBy(dx: 1, dy: 1)))
            }
        }
        let covered = frames.reduce(0) { $0 + $1.width * $1.height }
        #expect(covered > 0.98 * whole.width * whole.height)
        #expect(covered <= whole.width * whole.height)

        // Each pane's text is as wide as the pane, under the caption.
        for view in panes.editor.panes {
            #expect(view.scrollView.frame.minY == PaneView.captionStripHeight)
            #expect(abs(view.scrollView.frame.width - view.bounds.width) <= 1)
            #expect(abs(view.textView.frame.width - view.scrollView.contentSize.width) <= 1)
            #expect(view.document.textStorage.layoutManagers.count == 1)
        }

        // The panes are closed one by one, until only C is left.
        let c = try panes.pane("C")
        let documents = panes.editor.panes.map(\.document)
        panes.close("B")
        #expect(panes.names == ["A", "D", "F", "C", "E"])
        panes.close("A")
        #expect(panes.names == ["D", "F", "C", "E"])
        panes.close("F")
        #expect(panes.names == ["D", "C", "E"])
        panes.close("D")
        #expect(panes.names == ["C", "E"])

        // C and E have the whole editor between them.
        let cFrame = try panes.frame(of: "C")
        let eFrame = try panes.frame(of: "E")
        #expect(Self.isClose(cFrame, NSRect(x: 0, y: 0, width: 450, height: 600)), "C is at \(cFrame)")
        #expect(Self.isClose(eFrame, NSRect(x: 451, y: 0, width: 449, height: 600)), "E is at \(eFrame)")

        panes.close("E")
        #expect(panes.names == ["C"])
        let last = try panes.pane("C")
        #expect(last === c)
        #expect(panes.editor.subviews.count == 1)
        #expect(panes.editor.subviews.first === c)
        let lastFrame = try panes.frame(of: "C")
        #expect(Self.isClose(lastFrame, whole), "C is at \(lastFrame)")
        #expect(c.textView.string == "C text")

        // No pane that was closed still holds on to its note's text.
        for document in documents {
            #expect(document.textStorage.layoutManagers.count == (document === c.document ? 1 : 0))
        }
        // And the pane that is left works as before.
        c.textView.insertText("!", replacementRange: NSRange(location: 6, length: 0))
        #expect(c.textView.string == "C text!")
    }

    // MARK: Notes in panes

    @Test("Three panes on the same note share its text")
    func sameNoteInThreePanes() throws {
        let shared = UUID()
        let panes = NamedPanes("A", text: "Shared text", noteID: shared)
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: "Shared text", noteID: shared)
        panes.split("B", .stacked, adding: "C", text: "Shared text", noteID: shared)

        let a = try panes.pane("A")
        let b = try panes.pane("B")
        let c = try panes.pane("C")
        #expect(a.document === b.document)
        #expect(b.document === c.document)
        #expect(a.document.textStorage.layoutManagers.count == 3)

        // Typing in one pane appears in the others straight away.
        c.textView.insertText("!", replacementRange: NSRange(location: 11, length: 0))
        #expect(a.textView.string == "Shared text!")
        #expect(b.textView.string == "Shared text!")

        // Each pane has a selection of its own.
        a.textView.setSelectedRange(NSRange(location: 0, length: 6))
        #expect(c.textView.selectedRange() != a.textView.selectedRange())

        // Closing one of them leaves the text with the other two.
        panes.close("B")
        #expect(panes.names == ["A", "C"])
        #expect(a.document === c.document)
        #expect(a.document.textStorage.layoutManagers.count == 2)
        #expect(a.textView.string == "Shared text!")
        #expect(c.textView.string == "Shared text!")
        #expect(a.textView.selectedRange() == NSRange(location: 0, length: 6))
    }

    @Test("A long note stays at its very top while the panes around it come and go")
    func longNoteStaysAtTheTop() throws {
        let panes = NamedPanes("A", text: PaneEditorViewTests.longText)
        defer { panes.window.close() }
        let a = try panes.pane("A")
        panes.settle()
        #expect(PaneEditorViewTests.offset(of: a) == 0)

        // A pane on its right, then one underneath it with a long note of its own.
        panes.split("A", .sideBySide, adding: "B")
        panes.settle()
        #expect(PaneEditorViewTests.offset(of: a) == 0)

        panes.split("A", .stacked, adding: "C", text: PaneEditorViewTests.longText)
        panes.settle()
        let c = try panes.pane("C")
        #expect(PaneEditorViewTests.offset(of: a) == 0)
        #expect(PaneEditorViewTests.offset(of: c) == 0)
        // Both notes are long enough to scroll, so they are not at the top for lack of text.
        #expect(a.textView.frame.height > a.scrollView.contentSize.height + 100)
        #expect(c.textView.frame.height > c.scrollView.contentSize.height + 100)

        panes.split("B", .stacked, adding: "D")
        panes.settle()
        #expect(PaneEditorViewTests.offset(of: a) == 0)
        #expect(PaneEditorViewTests.offset(of: c) == 0)

        // And they go again, one by one.
        panes.close("B")
        panes.settle()
        #expect(PaneEditorViewTests.offset(of: a) == 0)
        #expect(PaneEditorViewTests.offset(of: c) == 0)
        panes.close("A")
        panes.settle()
        #expect(PaneEditorViewTests.offset(of: c) == 0)
        panes.close("D")
        panes.settle()
        #expect(panes.names == ["C"])
        #expect(PaneEditorViewTests.offset(of: c) == 0)
    }

    // MARK: The pane the person is working in

    @Test("Moving the insertion point into any pane makes it the one being worked in")
    func movingIntoANestedPane() throws {
        let panes = NamedPanes("A", text: "First")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: "Second")
        panes.split("B", .stacked, adding: "C", text: "Third")

        var reported: [Pane.ID] = []
        panes.editor.onActivePaneChange = { reported.append($0) }
        #expect(panes.editor.activePaneID == panes.id("A"))

        for name in ["C", "B", "A"] {
            let view = try panes.pane(name)
            panes.window.makeFirstResponder(view.textView)
            #expect(panes.editor.activePaneID == panes.id(name))

            // Its caption stands out, and the others are dimmed.
            for other in panes.names {
                let colour = try panes.pane(other).captionLabel.textColor
                let expected = other == name ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor
                #expect(colour == expected, "the caption of \(other) while working in \(name)")
            }
        }
        #expect(reported == [panes.id("C"), panes.id("B"), panes.id("A")])
    }

    @Test("The insertion point goes to the pane the person carries on in")
    func insertionPointFollows() throws {
        let panes = NamedPanes("A", text: "First")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B", text: "Second")
        let window = panes.window
        let a = try panes.pane("A")
        let b = try panes.pane("B")

        var reported: [Pane.ID] = []
        panes.editor.onActivePaneChange = { reported.append($0) }
        window.makeFirstResponder(b.textView)
        #expect(reported == [panes.id("B")])

        // The person is in B and splits it. The new pane, C, is the one to type in.
        panes.split("B", .stacked, adding: "C", active: "C")
        let c = try panes.pane("C")
        #expect(window.firstResponder === c.textView)
        #expect(panes.editor.activePaneID == panes.id("C"))
        // The store asks for the insertion point to go there as well, which changes nothing.
        panes.editor.focus()
        #expect(window.firstResponder === c.textView)

        // The person closes C. They carry on in B, next to where it was.
        panes.close("C", active: "B")
        #expect(window.firstResponder === b.textView)
        #expect(panes.editor.activePaneID == panes.id("B"))

        // With the insertion point outside the editor, say in the search field, a split
        // leaves it there until the store asks for it.
        window.makeFirstResponder(nil)
        panes.split("A", .stacked, adding: "D", active: "D")
        let d = try panes.pane("D")
        #expect(window.firstResponder !== d.textView)
        #expect(window.firstResponder !== a.textView)
        #expect(panes.editor.activePaneID == panes.id("D"))
        panes.editor.focus()
        #expect(window.firstResponder === d.textView)

        // The editor was told where the person is each time, so it had nothing to report.
        #expect(reported == [panes.id("B")])
    }

    // MARK: Room to split

    @Test("A pane has room to be split when both halves would be big enough")
    func roomToSplit() throws {
        let panes = NamedPanes("A")
        defer { panes.window.close() }
        let editor = panes.editor
        #expect(editor.hasRoom(toSplit: panes.id("A"), .sideBySide))
        #expect(editor.hasRoom(toSplit: panes.id("A"), .stacked))

        panes.split("A", .sideBySide, adding: "B")
        let outer = try panes.splitView(around: "A")
        let a = try panes.pane("A")

        // A is exactly wide enough for two panes with a divider between them.
        let needed = 2 * PaneEditorView.smallestNewPane.width + 1
        outer.setPosition(needed, ofDividerAt: 0)
        editor.layoutSubtreeIfNeeded()
        #expect(a.frame.width == needed)
        #expect(editor.hasRoom(toSplit: panes.id("A"), .sideBySide))

        // And then a point too narrow. It is still tall enough for a pane underneath, and
        // B is wide enough for a pane beside it.
        outer.setPosition(needed - 1, ofDividerAt: 0)
        editor.layoutSubtreeIfNeeded()
        #expect(a.frame.width == needed - 1)
        #expect(!editor.hasRoom(toSplit: panes.id("A"), .sideBySide))
        #expect(editor.hasRoom(toSplit: panes.id("A"), .stacked))
        #expect(editor.hasRoom(toSplit: panes.id("B"), .sideBySide))

        // B is split down, and its lower half once more: 600 points high, then 299, then
        // 149, which is too short for two panes.
        panes.split("B", .stacked, adding: "C")
        #expect(editor.hasRoom(toSplit: panes.id("C"), .stacked))
        panes.split("C", .stacked, adding: "D")
        #expect(!editor.hasRoom(toSplit: panes.id("C"), .stacked))
        #expect(!editor.hasRoom(toSplit: panes.id("D"), .stacked))
        #expect(editor.hasRoom(toSplit: panes.id("B"), .stacked))

        // A pane that is not in the editor cannot be split.
        #expect(!editor.hasRoom(toSplit: UUID(), .stacked))

        // An editor with no size yet does not stand in the way.
        let unsized = PaneEditorView(frame: .zero)
        let only = unsized.paneLayout.panes[0].id
        #expect(unsized.hasRoom(toSplit: only, .sideBySide))
        #expect(unsized.hasRoom(toSplit: only, .stacked))
    }

    @Test("The store only splits a pane that the editor has room to split")
    func storeAsksTheEditorForRoom() {
        let store = NoteStore(notes: PaneArrangementTests.threeNotes())
        let (editor, window) = Self.makeEditor()
        defer { window.close() }
        store.roomToSplit = { [weak editor] pane, direction in
            editor?.hasRoom(toSplit: pane, direction) ?? true
        }
        Self.show(store, in: editor)

        // To the right: the pane is 900 points wide, the next one 449, and the one after
        // that 224, which is too narrow for two panes.
        #expect(store.splitActivePane(.sideBySide))
        Self.show(store, in: editor)
        #expect(store.splitActivePane(.sideBySide))
        Self.show(store, in: editor)
        #expect(!store.splitActivePane(.sideBySide))
        #expect(store.outline == "(First | (empty | empty))")
        #expect(editor.panes.count == 3)

        // That pane is tall enough to split down, and so is its lower half, once.
        #expect(store.splitActivePane(.stacked))
        Self.show(store, in: editor)
        #expect(store.splitActivePane(.stacked))
        Self.show(store, in: editor)
        #expect(!store.splitActivePane(.stacked))
        #expect(store.outline == "(First | (empty | (empty / (empty / empty))))")
        #expect(editor.panes.count == 5)
        #expect(editor.activePaneID == store.activePaneID)
        #expect(editor.panes.map(\.captionLabel.stringValue) == ["First", "New Note", "New Note", "New Note", "New Note"])

        // Closing the last pane gives the one above it the room to be split again.
        store.closeActivePane()
        Self.show(store, in: editor)
        #expect(editor.panes.count == 4)
        #expect(editor.activePaneID == store.activePaneID)
        #expect(store.splitActivePane(.stacked))
    }

    @Test("The window gives the store a way to ask the editor whether a pane has room")
    func roomCheckComesFromTheEditor() async throws {
        /// Holds what the editor hands over.
        final class Received {
            var roomCheck: ((Pane.ID, SplitDirection) -> Bool)?
        }

        _ = NSApplication.shared
        let frame = NSRect(x: 0, y: 0, width: 600, height: 500)
        let window = NSWindow(
            contentRect: frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        // Two panes side by side, each about 300 points wide and 500 high.
        let first = Pane(noteID: UUID())
        let second = Pane(noteID: UUID())
        let layout = PaneLayout.pane(first).splitting(first.id, .sideBySide, adding: second)
        let received = Received()
        let host = NSHostingView(rootView: PaneEditor(
            layout: layout,
            contents: [:],
            activePane: first.id,
            fontSize: CGFloat(EditorTextSize.standard),
            focusesOnAppear: false,
            focusRequests: 0,
            onTextChange: { _, _ in },
            onActivePaneChange: { _ in },
            onRoomCheckReady: { received.roomCheck = $0 }
        ))
        host.frame = frame
        window.contentView = host

        // Give SwiftUI a few turns of the run loop to put the editor in place and size it.
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        host.layoutSubtreeIfNeeded()

        let hasRoom = try #require(received.roomCheck)
        // Too narrow for another pane beside it, and tall enough for one underneath.
        #expect(!hasRoom(first.id, .sideBySide))
        #expect(!hasRoom(second.id, .sideBySide))
        #expect(hasRoom(first.id, .stacked))
        #expect(hasRoom(second.id, .stacked))
        #expect(!hasRoom(UUID(), .stacked))
    }

    // MARK: Dividers

    @Test("No pane can be dragged away to nothing, whichever divider is dragged")
    func nestedMinimumSizes() throws {
        let smallest = PaneEditorView.minimumPaneLength

        // Two splits that run the same way: A and B on the left of C.
        do {
            let panes = NamedPanes("A")
            defer { panes.window.close() }
            panes.split("A", .sideBySide, adding: "C")
            panes.split("A", .sideBySide, adding: "B")
            #expect(panes.names == ["A", "B", "C"])
            let outer = panes.editor.splitView

            // Dragged as far left as it goes, the divider still leaves room for A and for B.
            outer.setPosition(0, ofDividerAt: 0)
            panes.editor.layoutSubtreeIfNeeded()
            let a = try panes.frame(of: "A")
            let b = try panes.frame(of: "B")
            #expect(abs(a.width - smallest) <= 1, "A is \(a.width) wide")
            #expect(abs(b.width - smallest) <= 1, "B is \(b.width) wide")

            // And as far right as it goes, room for C.
            outer.setPosition(10_000, ofDividerAt: 0)
            panes.editor.layoutSubtreeIfNeeded()
            let c = try panes.frame(of: "C")
            #expect(abs(c.width - smallest) <= 1, "C is \(c.width) wide")
        }

        // A split inside one that runs the other way: A on the left of B above C.
        do {
            let panes = NamedPanes("A")
            defer { panes.window.close() }
            panes.split("A", .sideBySide, adding: "B")
            panes.split("B", .stacked, adding: "C")
            let outer = panes.editor.splitView
            let inner = try panes.splitView(around: "B")

            outer.setPosition(10_000, ofDividerAt: 0)
            panes.editor.layoutSubtreeIfNeeded()
            var b = try panes.frame(of: "B")
            var c = try panes.frame(of: "C")
            #expect(abs(b.width - smallest) <= 1, "B is \(b.width) wide")
            #expect(abs(c.width - smallest) <= 1, "C is \(c.width) wide")

            inner.setPosition(0, ofDividerAt: 0)
            panes.editor.layoutSubtreeIfNeeded()
            b = try panes.frame(of: "B")
            #expect(abs(b.height - smallest) <= 1, "B is \(b.height) high")

            inner.setPosition(10_000, ofDividerAt: 0)
            panes.editor.layoutSubtreeIfNeeded()
            c = try panes.frame(of: "C")
            #expect(abs(c.height - smallest) <= 1, "C is \(c.height) high")
        }
    }

    @Test("Every divider keeps its place, in proportion, when the window is resized")
    func proportionsOnResize() throws {
        let panes = NamedPanes("A")
        defer { panes.window.close() }
        panes.split("A", .sideBySide, adding: "B")
        panes.split("B", .stacked, adding: "C")
        let outer = panes.editor.splitView
        let inner = try panes.splitView(around: "B")

        // A third of the way across, and a third of the way down, as if dragged there.
        outer.setPosition(300, ofDividerAt: 0)
        panes.editor.layoutSubtreeIfNeeded()
        inner.setPosition(200, ofDividerAt: 0)
        panes.editor.layoutSubtreeIfNeeded()
        var a = try panes.frame(of: "A")
        var b = try panes.frame(of: "B")
        #expect(abs(a.width - 300) <= 1)
        #expect(abs(b.height - 200) <= 1)
        #expect(abs(b.width - 599) <= 1)

        panes.window.setContentSize(NSSize(width: 1200, height: 900))
        panes.editor.layoutSubtreeIfNeeded()
        a = try panes.frame(of: "A")
        b = try panes.frame(of: "B")
        let c = try panes.frame(of: "C")
        #expect(abs(a.width - 400) <= 3, "A is \(a.width) wide")
        #expect(abs(a.height - 900) <= 1)
        #expect(abs(b.height - 300) <= 3, "B is \(b.height) high")
        #expect(abs(b.maxX - 1200) <= 1)
        #expect(abs(c.maxY - 900) <= 1)
        #expect(abs(c.minX - b.minX) <= 1)

        // Showing the same arrangement again, as every edit does, moves nothing.
        panes.show()
        let aAgain = try panes.frame(of: "A")
        let bAgain = try panes.frame(of: "B")
        #expect(Self.isClose(aAgain, a))
        #expect(Self.isClose(bAgain, b))
    }
}
