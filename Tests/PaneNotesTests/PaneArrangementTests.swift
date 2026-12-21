import Foundation
import Testing
@testable import PaneNotes

/// How the panes are arranged and which note each one shows, with notes kept in memory.
///
/// The tests say what they expect with `outline`, which writes an arrangement in one line:
/// `(First | (Second / empty))` is a pane on the note "First" with, on its right, a pane on
/// "Second" above a pane on a note with nothing in it.
@MainActor
@Suite("Panes and their notes")
struct PaneArrangementTests {
    /// Three notes, listed in this order: First, Second, Third.
    static func threeNotes() -> [Note] {
        let now = Date()
        return ["First", "Second", "Third"].enumerated().map { index, text in
            Note(text: text, modified: now.addingTimeInterval(Double(-index)))
        }
    }

    /// A store with two panes side by side, the first note in the first pane and the second
    /// note in the second pane, and the person working in the second pane.
    static func splitStore() -> (store: NoteStore, notes: [Note]) {
        let notes = threeNotes()
        let store = NoteStore(notes: notes)
        store.splitActivePane(.sideBySide)
        store.select(notes[1].id)
        return (store, notes)
    }

    /// A store with three panes, `(First | (Second / Third))`, and the person working in
    /// the last one.
    static func threePaneStore() -> (store: NoteStore, notes: [Note]) {
        let (store, notes) = splitStore()
        store.splitActivePane(.stacked)
        store.select(notes[2].id)
        return (store, notes)
    }

    @Test("A store starts with one pane on the most recently edited note")
    func startsWithOnePane() {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        #expect(store.outline == "First")
        #expect(store.panes.count == 1)
        #expect(!store.hasSeveralPanes)
        #expect(store.paneNoteIDs == [notes[0].id])
        #expect(store.activePane == 0)
        #expect(store.selectedID == notes[0].id)
        #expect(store.paneNotes.map(\.text) == ["First"])
    }

    // MARK: Splitting

    @Test("A split opens the new pane on a new, empty note, and the person carries on in it")
    func splitOpensAnEmptyPane() throws {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        let focusRequests = store.editorFocusRequests
        #expect(store.splitActivePane(.sideBySide))

        #expect(store.outline == "(First | empty)")
        #expect(store.hasSeveralPanes)
        #expect(store.paneNoteIDs.count == 2)
        #expect(store.paneNoteIDs[0] == notes[0].id)
        let newID = try #require(store.paneNoteIDs[1])
        #expect(!notes.map(\.id).contains(newID))
        #expect(store.note(id: newID)?.text == "")
        #expect(store.notes.count == 4)

        #expect(store.activePane == 1)
        #expect(store.selectedID == newID)
        #expect(store.editorFocusRequests == focusRequests + 1)

        // The first pane's note is not copied, and not changed.
        #expect(store.paneNotes.map(\.text) == ["First", ""])
        store.updateText("Typed in the new pane", for: newID)
        #expect(store.paneNotes.map(\.text) == ["First", "Typed in the new pane"])
        #expect(store.note(id: notes[0].id)?.text == "First")
    }

    @Test("Splitting down puts the new pane underneath")
    func splitDown() {
        let store = NoteStore(notes: Self.threeNotes())
        store.splitActivePane(.stacked)
        #expect(store.outline == "(First / empty)")
        #expect(store.activePane == 1)
    }

    @Test("Any pane can be split again, either way, and the splits nest")
    func splitsNest() {
        let (store, notes) = Self.splitStore()

        // The pane on the right is split down.
        store.splitActivePane(.stacked)
        #expect(store.outline == "(First | (Second / empty))")
        #expect(store.activePane == 2)
        store.select(notes[2].id)
        #expect(store.outline == "(First | (Second / Third))")

        // The pane on the left is split down too, and its new pane is split to the right.
        store.activatePane(0)
        store.splitActivePane(.stacked)
        #expect(store.outline == "((First / empty) | (Second / Third))")
        #expect(store.activePane == 1)
        store.splitActivePane(.sideBySide)
        #expect(store.outline == "((First / (empty | empty)) | (Second / Third))")
        #expect(store.activePane == 2)

        // Five panes, and each of them on a note of its own.
        #expect(store.panes.count == 5)
        #expect(Set(store.paneNoteIDs.compactMap { $0 }).count == 5)
        #expect(Set(store.panes.map(\.id)).count == 5)
        #expect(store.notes.count == 5)
    }

    @Test("A split keeps the panes that were there, with their notes")
    func splitKeepsTheOtherPanes() {
        let (store, notes) = Self.threePaneStore()
        let before = store.panes

        store.activatePane(1)
        store.splitActivePane(.sideBySide)
        #expect(store.outline == "(First | ((Second | empty) / Third))")
        let after = store.panes
        #expect(after.count == 4)
        #expect(after[0] == before[0])
        #expect(after[1] == before[1])
        #expect(after[3] == before[2])
        #expect(after[3].noteID == notes[2].id)
    }

    @Test("A pane that is too small is not split")
    func noRoomToSplit() {
        let (store, _) = Self.splitStore()
        let active = store.activePaneID
        var askedAbout: [Pane.ID] = []
        var askedFor: [SplitDirection] = []
        // There is room for a pane underneath, and none for a pane on the right.
        store.roomToSplit = { pane, direction in
            askedAbout.append(pane)
            askedFor.append(direction)
            return direction == .stacked
        }
        let focusRequests = store.editorFocusRequests

        #expect(!store.splitActivePane(.sideBySide))
        #expect(store.outline == "(First | Second)")
        #expect(store.notes.count == 3)
        #expect(store.activePaneID == active)
        #expect(store.editorFocusRequests == focusRequests)

        #expect(store.splitActivePane(.stacked))
        #expect(store.outline == "(First | (Second / empty))")
        // It is the pane being worked in that is asked about.
        #expect(askedAbout == [active, active])
        #expect(askedFor == [.sideBySide, .stacked])
    }

    @Test("Splitting with no notes at all gives each pane an empty note of its own")
    func splittingWithNoNotes() throws {
        let store = NoteStore()
        #expect(store.paneNoteIDs == [nil] as [Note.ID?])
        #expect(store.outline == "none")

        store.splitActivePane(.stacked)
        #expect(store.outline == "(empty / empty)")
        let first = try #require(store.paneNoteIDs[0])
        let second = try #require(store.paneNoteIDs[1])
        #expect(first != second)
        #expect(store.notes.count == 2)
        #expect(store.activePane == 1)

        store.closeOtherPanes()
        #expect(store.paneNoteIDs == [second])
        #expect(store.notes.count == 1)
    }

    // MARK: Closing

    @Test("Closing a pane gives its space to the other half of its split, and the person carries on next to it")
    func closingAPane() {
        let (store, notes) = Self.threePaneStore()
        let focusRequests = store.editorFocusRequests

        // The lower pane on the right goes, and the upper one has the right side to itself.
        store.closeActivePane()
        #expect(store.outline == "(First | Second)")
        #expect(store.activePane == 1)
        #expect(store.selectedID == notes[1].id)
        #expect(store.editorFocusRequests == focusRequests + 1)
        // The note it showed is still in the list.
        #expect(store.notes.count == 3)

        store.closeActivePane()
        #expect(store.outline == "First")
        #expect(store.activePane == 0)
        #expect(!store.hasSeveralPanes)

        // The last pane cannot be closed.
        store.closeActivePane()
        #expect(store.outline == "First")
        #expect(store.selectedID == notes[0].id)
    }

    @Test("Closing a pane beside a split leaves that split to take its place")
    func closingBesideASplit() {
        let (store, notes) = Self.threePaneStore()
        store.activatePane(0)

        store.closeActivePane()
        #expect(store.outline == "(Second / Third)")
        // The person carries on in the pane next to where the closed one was.
        #expect(store.activePane == 0)
        #expect(store.selectedID == notes[1].id)
    }

    @Test("Closing a pane the person is not in leaves them where they are")
    func closingAnotherPane() {
        let (store, notes) = Self.threePaneStore()
        let first = store.panes[0]

        store.closePane(first.id)
        #expect(store.outline == "(Second / Third)")
        #expect(store.activePane == 1)
        #expect(store.selectedID == notes[2].id)

        // Closing a pane that is not there changes nothing.
        store.closePane(first.id)
        store.closePane(UUID())
        #expect(store.outline == "(Second / Third)")
        #expect(store.activePane == 1)
    }

    @Test("Closing a pane drops its note if the note has nothing in it and no other pane shows it")
    func closingAnEmptyPane() throws {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)

        // Split and straight back: the note that was there is still there, and the empty one has gone.
        store.splitActivePane(.sideBySide)
        #expect(store.notes.count == 4)
        store.closeActivePane()
        #expect(store.paneNoteIDs == [notes[0].id])
        #expect(store.notes.count == 3)

        // An empty note that two panes show stays until the second of them closes.
        store.splitActivePane(.stacked)
        let blank = try #require(store.selectedID)
        store.splitActivePane(.sideBySide)
        store.select(blank)
        #expect(store.outline == "(First / (empty | empty))")
        #expect(store.notes.count == 4)

        store.closeActivePane()
        #expect(store.outline == "(First / empty)")
        #expect(store.note(id: blank) != nil)

        store.closeActivePane()
        #expect(store.outline == "First")
        #expect(store.note(id: blank) == nil)
        #expect(store.notes.count == 3)
    }

    @Test("Closing the other panes keeps the pane being worked in")
    func closingTheOtherPanes() {
        // Working in the middle pane of three.
        do {
            let (store, notes) = Self.splitStore()
            store.splitActivePane(.stacked)
            #expect(store.outline == "(First | (Second / empty))")
            store.activatePane(1)
            let focusRequests = store.editorFocusRequests

            store.closeOtherPanes()
            #expect(store.outline == "Second")
            #expect(store.selectedID == notes[1].id)
            #expect(store.activePane == 0)
            #expect(!store.hasSeveralPanes)
            // The empty note of a pane that went has gone with it.
            #expect(store.notes.count == 3)
            #expect(store.editorFocusRequests == focusRequests + 1)

            // With one pane there is nothing to close.
            store.closeOtherPanes()
            #expect(store.outline == "Second")
            #expect(store.editorFocusRequests == focusRequests + 1)
        }
        // Working in the first pane.
        do {
            let (store, notes) = Self.threePaneStore()
            store.activatePane(0)
            store.closeOtherPanes()
            #expect(store.paneNoteIDs == [notes[0].id])
            #expect(store.selectedID == notes[0].id)
            #expect(store.notes.count == 3)
        }
    }

    // MARK: Moving between panes

    @Test("Next Pane and Previous Pane go round the panes in reading order")
    func steppingThroughThePanes() {
        let (store, notes) = Self.threePaneStore()
        #expect(store.activePane == 2)
        let focusRequests = store.editorFocusRequests

        // From the last pane, the next one is the first.
        store.activateNextPane()
        #expect(store.activePane == 0)
        #expect(store.selectedID == notes[0].id)
        store.activateNextPane()
        #expect(store.activePane == 1)
        #expect(store.selectedID == notes[1].id)

        store.activatePreviousPane()
        store.activatePreviousPane()
        #expect(store.activePane == 2)
        #expect(store.selectedID == notes[2].id)

        // Each move asks for the insertion point to follow, and changes nothing else.
        #expect(store.editorFocusRequests == focusRequests + 4)
        #expect(store.outline == "(First | (Second / Third))")
    }

    @Test("With one pane, Next Pane puts the insertion point in it")
    func steppingWithOnePane() {
        let store = NoteStore(notes: Self.threeNotes())
        let focusRequests = store.editorFocusRequests
        store.activateNextPane()
        store.activatePreviousPane()
        #expect(store.activePane == 0)
        #expect(store.editorFocusRequests == focusRequests + 2)
    }

    @Test("Moving into a pane that is not there is ignored")
    func activatingAMissingPane() {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        store.activatePane(1)
        #expect(store.activePane == 0)

        store.splitActivePane(.sideBySide)
        store.activatePane(2)
        store.activatePane(-1)
        store.activatePane(UUID())
        #expect(store.activePane == 1)
    }

    // MARK: Notes in panes

    @Test("Selecting a note shows it in the pane being worked in, and leaves the other panes alone")
    func selectingShowsInTheActivePane() {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        store.splitActivePane(.stacked)

        store.select(notes[1].id)
        #expect(store.paneNoteIDs == [notes[0].id, notes[1].id])
        // The empty note the pane opened on is gone, now that no pane shows it.
        #expect(store.notes.count == 3)

        store.activatePane(0)
        #expect(store.activePane == 0)
        #expect(store.selectedID == notes[0].id)
        store.select(notes[2].id)
        #expect(store.paneNoteIDs == [notes[2].id, notes[1].id])
        #expect(store.paneNotes.map(\.text) == ["Third", "Second"])
    }

    @Test("The same note can be put in more than one pane")
    func sameNoteInSeveralPanes() {
        let (store, notes) = Self.threePaneStore()
        store.select(notes[0].id)
        #expect(store.outline == "(First | (Second / First))")
        store.activatePane(1)
        store.select(notes[0].id)
        #expect(store.paneNoteIDs == [notes[0].id, notes[0].id, notes[0].id])
        #expect(store.paneNotes.map(\.text) == ["First", "First", "First"])
        #expect(store.notes.count == 3)
    }

    @Test("An empty note stays for as long as a pane shows it")
    func emptyNoteStaysWhileShown() throws {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        store.splitActivePane(.sideBySide)
        let blankID = try #require(store.paneNoteIDs[1])

        // Showing another note in the first pane does not disturb the second pane's empty note.
        store.activatePane(0)
        store.select(notes[2].id)
        #expect(store.paneNoteIDs == [notes[2].id, blankID])
        #expect(store.note(id: blankID) != nil)

        // It goes once its pane shows something else.
        store.activatePane(1)
        store.select(notes[1].id)
        #expect(store.note(id: blankID) == nil)
        #expect(store.notes.count == 3)
    }

    @Test("A new note goes in the pane being worked in")
    func newNoteGoesInTheActivePane() {
        let (store, notes) = Self.splitStore()

        let created = store.createNote()
        #expect(store.paneNoteIDs == [notes[0].id, created.id])
        #expect(store.notes.count == 4)

        // Asking again on the empty note reuses it.
        #expect(store.createNote().id == created.id)
        #expect(store.notes.count == 4)

        store.activatePane(0)
        let another = store.createNote()
        #expect(another.id != created.id)
        #expect(store.paneNoteIDs == [another.id, created.id])
        #expect(store.notes.count == 5)
    }

    @Test("Deleting a pane's note moves that pane to a note no other pane shows")
    func deleteMovesToANoteNotShown() {
        let (store, notes) = Self.splitStore()
        store.activatePane(0)

        // First is deleted. Second is next in the list, but the other pane shows it.
        store.deleteSelectedNote()
        #expect(store.paneNoteIDs == [notes[2].id, notes[1].id])
        #expect(store.activePane == 0)
    }

    @Test("With nothing else to show, a pane whose note is deleted gets a new, empty note")
    func deleteWithNothingElseToShow() throws {
        let now = Date()
        let first = Note(text: "First", modified: now)
        let second = Note(text: "Second", modified: now.addingTimeInterval(-1))
        let store = NoteStore(notes: [first, second])
        store.splitActivePane(.sideBySide)
        store.select(second.id)
        store.activatePane(0)

        store.deleteSelectedNote()
        let blankID = try #require(store.paneNoteIDs[0])
        #expect(blankID != first.id)
        #expect(blankID != second.id)
        #expect(store.note(id: blankID)?.text == "")
        #expect(store.paneNoteIDs[1] == second.id)
        #expect(store.notes.count == 2)
    }

    @Test("Deleting another pane's note leaves the pane being worked in alone")
    func deleteAnotherPanesNote() {
        let (store, notes) = Self.splitStore()
        store.activatePane(0)

        store.deleteNote(id: notes[1].id)
        #expect(store.paneNoteIDs == [notes[0].id, notes[2].id])
        #expect(store.activePane == 0)
        #expect(store.selectedID == notes[0].id)
    }

    @Test("Deleting a note that two panes show moves them to different notes")
    func deleteANoteInTwoPanes() {
        let (store, notes) = Self.splitStore()
        store.select(notes[0].id)
        #expect(store.paneNoteIDs == [notes[0].id, notes[0].id])

        // The pane being worked in, the second, gets first pick.
        store.deleteSelectedNote()
        #expect(store.paneNoteIDs == [notes[2].id, notes[1].id])
        #expect(store.notes.count == 2)
    }

    @Test("Deleting a note that three panes show gives each of them something of its own")
    func deleteANoteInThreePanes() {
        let (store, notes) = Self.threePaneStore()
        store.select(notes[0].id)
        store.activatePane(1)
        store.select(notes[0].id)
        store.activatePane(2)
        #expect(store.outline == "(First | (First / First))")

        // The pane being worked in gets first pick, and then the others in reading order.
        // Two notes are left for three panes, so the last pane to pick gets a new, empty note.
        store.deleteSelectedNote()
        #expect(store.outline == "(Third | (empty / Second))")
        #expect(store.activePane == 2)
        #expect(store.notes.count == 3)
    }

    @Test("With several panes, selecting nothing or a note that does not exist changes nothing")
    func selectingNothingWithSeveralPanes() {
        let (store, notes) = Self.splitStore()

        store.select(nil)
        #expect(store.paneNoteIDs == [notes[0].id, notes[1].id])
        store.select(UUID())
        #expect(store.paneNoteIDs == [notes[0].id, notes[1].id])
        #expect(store.notes.count == 3)

        // With one pane, selecting nothing still empties it.
        store.closeOtherPanes()
        store.select(nil)
        #expect(store.paneNoteIDs == [nil] as [Note.ID?])
        #expect(store.selectedID == nil)
        #expect(store.paneNotes.isEmpty)
    }
}

/// An arrangement of panes on its own: taking it apart, and writing it down.
@Suite("The arrangement of panes")
struct PaneLayoutTests {
    /// A layout in one line, with each pane as the name its note has in `names`. Panes side
    /// by side have `|` between them, and panes one above the other have `/`.
    static func outline(_ layout: PaneLayout, names: [Note.ID: String]) -> String {
        switch layout {
        case .pane(let pane):
            return pane.noteID.flatMap { names[$0] } ?? "none"
        case .split(let split):
            let between = split.direction == .sideBySide ? " | " : " / "
            return "(" + outline(split.first, names: names) + between + outline(split.second, names: names) + ")"
        }
    }

    /// Four panes on the notes A, B, C and D, arranged `(A | (B / (C | D)))`.
    static func fourPanes() -> (layout: PaneLayout, panes: [Pane], names: [Note.ID: String]) {
        let panes = (0..<4).map { _ in Pane(noteID: UUID()) }
        var names: [Note.ID: String] = [:]
        for (pane, name) in zip(panes, ["A", "B", "C", "D"]) {
            if let noteID = pane.noteID {
                names[noteID] = name
            }
        }
        var layout = PaneLayout.pane(panes[0])
        layout = layout.splitting(panes[0].id, .sideBySide, adding: panes[1])
        layout = layout.splitting(panes[1].id, .stacked, adding: panes[2])
        layout = layout.splitting(panes[2].id, .sideBySide, adding: panes[3])
        return (layout, panes, names)
    }

    @Test("Panes and splits are listed in reading order")
    func readingOrder() {
        let (layout, panes, names) = Self.fourPanes()
        #expect(Self.outline(layout, names: names) == "(A | (B / (C | D)))")
        #expect(layout.panes == panes)
        #expect(layout.splits.map(\.direction) == [.sideBySide, .stacked, .sideBySide])
        #expect(layout.pane(id: panes[2].id) == panes[2])
        #expect(layout.pane(id: UUID()) == nil)
    }

    @Test("Splitting a pane that is not there changes nothing")
    func splittingAMissingPane() {
        let (layout, _, _) = Self.fourPanes()
        #expect(layout.splitting(UUID(), .stacked, adding: Pane()) == layout)
        #expect(layout.showing(UUID(), inPane: UUID()) == layout)
    }

    @Test("Removing a pane names the pane next to where it was")
    func removingAPane() throws {
        let (layout, panes, names) = Self.fourPanes()

        // A pane that is the second half of its split: the pane before it is next to it.
        let withoutD = try #require(layout.removing(panes[3].id))
        #expect(Self.outline(withoutD.layout, names: names) == "(A | (B / C))")
        #expect(withoutD.neighbour == panes[2].id)

        // A pane that is the first half: the pane after it is.
        let withoutB = try #require(layout.removing(panes[1].id))
        #expect(Self.outline(withoutB.layout, names: names) == "(A | (C | D))")
        #expect(withoutB.neighbour == panes[2].id)

        let withoutA = try #require(layout.removing(panes[0].id))
        #expect(Self.outline(withoutA.layout, names: names) == "(B / (C | D))")
        #expect(withoutA.neighbour == panes[1].id)

        // The panes that stay keep who they are.
        #expect(withoutA.layout.panes == [panes[1], panes[2], panes[3]])

        // Not a pane of this layout, and the only pane of a layout.
        #expect(layout.removing(UUID())?.neighbour == nil)
        #expect(PaneLayout.pane(panes[0]).removing(panes[0].id)?.neighbour == nil)
    }

    @Test("Two layouts have the same shape when the same panes and splits are in the same places")
    func sameShape() throws {
        let (layout, panes, _) = Self.fourPanes()
        #expect(layout.hasSameShape(as: layout))
        // Another note in a pane is not another shape.
        #expect(layout.showing(UUID(), inPane: panes[1].id).hasSameShape(as: layout))
        #expect(layout.showing(nil, inPane: panes[3].id).hasSameShape(as: layout))

        let withoutD = try #require(layout.removing(panes[3].id)).layout
        #expect(!withoutD.hasSameShape(as: layout))
        #expect(!layout.hasSameShape(as: withoutD))
        // Splitting the same pane again makes a new pane and a new split.
        let again = withoutD.splitting(panes[2].id, .sideBySide, adding: Pane())
        #expect(!again.hasSameShape(as: layout))
    }

    @Test("A layout that is written down comes back with the same splits and notes")
    func writtenDownAndBack() throws {
        let (layout, panes, names) = Self.fourPanes()
        let emptied = layout.showing(nil, inPane: panes[1].id)

        let back = try #require(PaneLayout(saved: emptied.saved))
        #expect(Self.outline(back, names: names) == "(A | (none / (C | D)))")
        #expect(back.panes.map(\.noteID) == emptied.panes.map(\.noteID))
        #expect(back.splits.map(\.direction) == [.sideBySide, .stacked, .sideBySide])

        // One pane on its own.
        let one = try #require(PaneLayout(saved: PaneLayout.pane(panes[0]).saved))
        #expect(Self.outline(one, names: names) == "A")
    }

    @Test(
        "Text that is not a layout is not taken for one",
        arguments: [
            "",
            "nonsense",
            "[]",
            "{}",
            "{\"direction\":\"sideBySide\"}",
            "{\"direction\":\"diagonal\",\"halves\":[{\"note\":\"\"},{\"note\":\"\"}]}",
            "{\"direction\":\"stacked\",\"halves\":[{\"note\":\"\"}]}",
            "{\"direction\":\"stacked\",\"halves\":[{\"note\":\"\"},{\"note\":\"\"},{\"note\":\"\"}]}",
            "{\"direction\":\"stacked\",\"halves\":[{\"note\":\"\"},{}]}",
        ]
    )
    func nonsenseIsNotALayout(text: String) {
        #expect(PaneLayout(saved: text) == nil)
    }

    @Test("A layout with more panes than any window holds is not taken back")
    func tooManyPanes() {
        var layout = PaneLayout.pane(Pane())
        while layout.panes.count < PaneLayout.mostPanesRemembered {
            layout = layout.splitting(layout.panes[0].id, .stacked, adding: Pane())
        }
        #expect(PaneLayout(saved: layout.saved)?.panes.count == PaneLayout.mostPanesRemembered)

        layout = layout.splitting(layout.panes[0].id, .sideBySide, adding: Pane())
        #expect(PaneLayout(saved: layout.saved) == nil)
    }
}

/// Remembers the arrangement of panes in memory, in place of the app's preferences.
final class MemoryInPlaceOfPreferences: ArrangementMemory {
    var values: [String: Any] = [:]

    func string(forKey defaultName: String) -> String? {
        values[defaultName] as? String
    }

    func stringArray(forKey defaultName: String) -> [String]? {
        values[defaultName] as? [String]
    }

    func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value
    }
}

/// What comes back after a relaunch, against real files in a throwaway folder and
/// preferences that live in memory.
@MainActor
@Suite("Remembering the panes between launches")
final class PaneMemoryTests {
    private let folder: URL
    private let storage: NoteFileStorage
    private let memory = MemoryInPlaceOfPreferences()

    init() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneNotesTests-\(UUID().uuidString)", isDirectory: true)
        storage = NoteFileStorage(
            directory: folder.appendingPathComponent("Notes", isDirectory: true),
            movesDeletedNotesToTrash: false
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A launch of the app. The long delay means it only saves when a test calls `flush()`.
    private func launch() -> NoteStore {
        NoteStore(storage: storage, saveDelay: .seconds(3600), defaults: memory)
    }

    /// A first launch, then a second note that is edited after the welcome note.
    private func launchWithTwoNotes() throws -> (store: NoteStore, welcomeID: Note.ID, newerID: Note.ID) {
        let store = launch()
        let welcomeID = try #require(store.selectedID)
        let newer = store.createNote()
        store.updateText("A newer note", for: newer.id)
        store.flush()
        return (store, welcomeID, newer.id)
    }

    /// The note in each pane, as the preferences have it. Empty when they hold no arrangement.
    private var rememberedNoteIDs: [Note.ID?] {
        guard let saved = memory.string(forKey: NoteStore.layoutKey),
              let layout = PaneLayout(saved: saved) else { return [] }
        return layout.panes.map(\.noteID)
    }

    /// The number of panes, as the preferences have it for the menus.
    private var rememberedPaneCount: Int? {
        memory.values[NoteStore.paneCountKey] as? Int
    }

    @Test("With nothing remembered, there is one pane on the most recently edited note")
    func nothingRemembered() throws {
        let (_, _, newerID) = try launchWithTwoNotes()
        memory.values = [:]

        let relaunched = launch()
        #expect(relaunched.outline == "A newer note")
        #expect(relaunched.paneNoteIDs == [newerID])
        #expect(relaunched.notes.count == 2)
    }

    @Test("One pane comes back on the note it showed")
    func onePaneComesBack() throws {
        let (store, welcomeID, _) = try launchWithTwoNotes()
        store.select(welcomeID)

        let relaunched = launch()
        #expect(!relaunched.hasSeveralPanes)
        #expect(relaunched.paneNoteIDs == [welcomeID])
        #expect(relaunched.selectedID == welcomeID)
    }

    @Test("A split and each pane's note come back")
    func splitComesBack() throws {
        let (store, welcomeID, newerID) = try launchWithTwoNotes()
        store.splitActivePane(.stacked)
        store.select(welcomeID)
        #expect(store.paneNoteIDs == [newerID, welcomeID])
        #expect(rememberedNoteIDs == [newerID, welcomeID])
        store.flush()

        let relaunched = launch()
        #expect(relaunched.outline == store.outline)
        #expect(relaunched.paneLayout.splits.map(\.direction) == [.stacked])
        #expect(relaunched.paneNoteIDs == [newerID, welcomeID])
        // The person starts in the first pane.
        #expect(relaunched.activePane == 0)
        #expect(relaunched.notes.count == 2)
    }

    @Test("Splits inside splits come back as they were")
    func nestedSplitsComeBack() throws {
        let (store, welcomeID, newerID) = try launchWithTwoNotes()
        store.splitActivePane(.sideBySide)
        store.select(welcomeID)
        store.splitActivePane(.stacked)
        store.select(newerID)
        store.activatePane(0)
        store.splitActivePane(.stacked)
        let typed = try #require(store.selectedID)
        store.updateText("Typed in a new pane", for: typed)
        #expect(store.paneNoteIDs == [newerID, typed, welcomeID, newerID])
        #expect(rememberedPaneCount == 4)
        store.flush()

        let relaunched = launch()
        #expect(relaunched.outline == store.outline)
        #expect(relaunched.paneLayout.splits.map(\.direction) == [.sideBySide, .stacked, .stacked])
        #expect(relaunched.paneNoteIDs == [newerID, typed, welcomeID, newerID])
        #expect(relaunched.activePane == 0)
        #expect(relaunched.notes.count == 3)
        #expect(rememberedPaneCount == 4)
    }

    @Test("The same note in two panes comes back in both")
    func sameNoteComesBack() throws {
        let (store, _, newerID) = try launchWithTwoNotes()
        store.splitActivePane(.sideBySide)
        store.select(newerID)
        store.flush()

        let relaunched = launch()
        #expect(relaunched.paneNoteIDs == [newerID, newerID])
        #expect(relaunched.notes.count == 2)
    }

    @Test("A pane that was left empty comes back empty, and its note is never saved")
    func emptyPaneComesBackEmpty() throws {
        let (store, _, newerID) = try launchWithTwoNotes()
        store.splitActivePane(.sideBySide)
        let leftEmpty = try #require(store.paneNoteIDs[1])
        store.flush()
        #expect(!FileManager.default.fileExists(atPath: storage.fileURL(for: leftEmpty).path))

        let relaunched = launch()
        #expect(relaunched.outline == "(A newer note | empty)")
        #expect(relaunched.paneNoteIDs[0] == newerID)
        let blankID = try #require(relaunched.paneNoteIDs[1])
        #expect(blankID != leftEmpty)
        #expect(relaunched.note(id: blankID)?.text == "")
        #expect(relaunched.notes.count == 3)

        relaunched.flush()
        #expect(!relaunched.hasUnsavedChanges)
        #expect(!FileManager.default.fileExists(atPath: storage.fileURL(for: blankID).path))
    }

    @Test("Closing panes, and deleting a note, are remembered too")
    func laterChangesAreRemembered() throws {
        let (store, welcomeID, newerID) = try launchWithTwoNotes()
        store.splitActivePane(.sideBySide)
        store.select(welcomeID)
        #expect(rememberedPaneCount == 2)
        store.closeOtherPanes()
        #expect(rememberedPaneCount == 1)
        #expect(rememberedNoteIDs == [welcomeID])

        store.deleteSelectedNote()
        #expect(rememberedNoteIDs == [newerID])
        store.flush()

        let relaunched = launch()
        #expect(relaunched.paneNoteIDs == [newerID])
        #expect(relaunched.notes.count == 1)
    }

    @Test("Text in the preferences that makes no sense is ignored")
    func nonsenseIsIgnored() throws {
        let (_, _, newerID) = try launchWithTwoNotes()
        memory.values = [
            NoteStore.layoutKey: "{\"direction\":\"diagonal\"}",
            NoteStore.earlierSplitKey: "diagonal",
            NoteStore.earlierPaneNotesKey: ["not a note", "", "three", "panes"],
        ]

        let relaunched = launch()
        #expect(!relaunched.hasSeveralPanes)
        #expect(relaunched.paneNoteIDs == [newerID])
        // What the store starts with is written down straight away, for the menus.
        #expect(rememberedNoteIDs == [newerID])
        #expect(rememberedPaneCount == 1)
    }

    // MARK: What version 0.2 remembered

    @Test("Two panes remembered by version 0.2 come back, and are written down the new way")
    func twoPanesFromTheLastVersion() throws {
        let (_, welcomeID, newerID) = try launchWithTwoNotes()
        memory.values = [
            NoteStore.earlierSplitKey: "sideBySide",
            NoteStore.earlierPaneNotesKey: [welcomeID.uuidString, newerID.uuidString],
        ]

        let relaunched = launch()
        #expect(relaunched.paneLayout.splits.map(\.direction) == [.sideBySide])
        #expect(relaunched.paneNoteIDs == [welcomeID, newerID])
        #expect(relaunched.activePane == 0)
        #expect(relaunched.notes.count == 2)

        #expect(rememberedNoteIDs == [welcomeID, newerID])
        #expect(rememberedPaneCount == 2)
        // What version 0.2 wrote is left as it was.
        #expect(memory.string(forKey: NoteStore.earlierSplitKey) == "sideBySide")
        #expect(memory.stringArray(forKey: NoteStore.earlierPaneNotesKey) == [welcomeID.uuidString, newerID.uuidString])
    }

    @Test("One pane remembered by version 0.2 comes back on its note")
    func onePaneFromTheLastVersion() throws {
        let (_, welcomeID, _) = try launchWithTwoNotes()
        memory.values = [
            NoteStore.earlierSplitKey: "single",
            NoteStore.earlierPaneNotesKey: [welcomeID.uuidString],
        ]

        let relaunched = launch()
        #expect(!relaunched.hasSeveralPanes)
        #expect(relaunched.paneNoteIDs == [welcomeID])
    }

    @Test("What is written down the new way counts for more than what version 0.2 left")
    func theNewWayWins() throws {
        let (store, welcomeID, newerID) = try launchWithTwoNotes()
        store.select(welcomeID)
        memory.values[NoteStore.earlierSplitKey] = "stacked"
        memory.values[NoteStore.earlierPaneNotesKey] = [newerID.uuidString, newerID.uuidString]

        let relaunched = launch()
        #expect(!relaunched.hasSeveralPanes)
        #expect(relaunched.paneNoteIDs == [welcomeID])
    }

    @Test("A first pane whose note is gone shows the most recent note that no other pane shows")
    func firstPaneFallsBack() throws {
        let (_, welcomeID, newerID) = try launchWithTwoNotes()
        memory.values = [
            NoteStore.earlierSplitKey: "sideBySide",
            NoteStore.earlierPaneNotesKey: [UUID().uuidString, newerID.uuidString],
        ]

        let relaunched = launch()
        #expect(relaunched.paneLayout.splits.map(\.direction) == [.sideBySide])
        #expect(relaunched.paneNoteIDs == [welcomeID, newerID])
        #expect(relaunched.notes.count == 2)
    }

    @Test("A split remembered without a note for each pane opens with an empty second pane")
    func splitWithoutNotes() throws {
        let (_, _, newerID) = try launchWithTwoNotes()
        memory.values = [NoteStore.earlierSplitKey: "stacked"]

        let relaunched = launch()
        #expect(relaunched.outline == "(A newer note / empty)")
        #expect(relaunched.paneNoteIDs[0] == newerID)
        let blankID = try #require(relaunched.paneNoteIDs[1])
        #expect(relaunched.note(id: blankID)?.text == "")
        #expect(relaunched.notes.count == 3)
    }
}
