import Foundation
import Testing
@testable import PaneNotes

/// Which note each pane shows, with notes kept in memory.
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

    /// A store split in two, with the first note in the first pane and the second note in
    /// the second pane, and the person working in the second pane.
    static func splitStore() -> (store: NoteStore, notes: [Note]) {
        let notes = threeNotes()
        let store = NoteStore(notes: notes)
        store.setSplit(.sideBySide)
        store.select(notes[1].id)
        return (store, notes)
    }

    @Test("A store starts with one pane on the most recently edited note")
    func startsWithOnePane() {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        #expect(store.split == .single)
        #expect(store.paneNoteIDs == [notes[0].id])
        #expect(store.activePane == 0)
        #expect(store.selectedID == notes[0].id)
        #expect(store.paneNotes.map(\.text) == ["First"])
    }

    @Test("A second pane opens on a new, empty note, and the person carries on in it")
    func splitOpensAnEmptyPane() throws {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        let focusRequests = store.editorFocusRequests
        store.setSplit(.sideBySide)

        #expect(store.split == .sideBySide)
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

    @Test("Selecting a note shows it in the pane being worked in, and leaves the other pane alone")
    func selectingShowsInTheActivePane() {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        store.setSplit(.stacked)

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

    @Test("The same note can be put in both panes")
    func sameNoteInBothPanes() {
        let (store, notes) = Self.splitStore()
        store.select(notes[0].id)
        #expect(store.paneNoteIDs == [notes[0].id, notes[0].id])
        #expect(store.paneNotes.map(\.text) == ["First", "First"])
        #expect(store.notes.count == 3)
    }

    @Test("Changing between side by side and top and bottom keeps both panes' notes")
    func changingDirectionKeepsTheNotes() {
        let (store, notes) = Self.splitStore()
        let focusRequests = store.editorFocusRequests

        store.setSplit(.stacked)
        #expect(store.split == .stacked)
        #expect(store.paneNoteIDs == [notes[0].id, notes[1].id])
        #expect(store.activePane == 1)
        #expect(store.notes.count == 3)
        #expect(store.editorFocusRequests == focusRequests)
    }

    @Test("Going back to one pane keeps the pane being worked in")
    func backToOnePaneKeepsTheActivePane() {
        // Working in the second pane.
        do {
            let (store, notes) = Self.splitStore()
            store.setSplit(.single)
            #expect(store.split == .single)
            #expect(store.paneNoteIDs == [notes[1].id])
            #expect(store.activePane == 0)
            #expect(store.selectedID == notes[1].id)
            #expect(store.notes.count == 3)
        }
        // Working in the first pane.
        do {
            let (store, notes) = Self.splitStore()
            store.activatePane(0)
            store.setSplit(.single)
            #expect(store.paneNoteIDs == [notes[0].id])
            #expect(store.selectedID == notes[0].id)
            #expect(store.notes.count == 3)
        }
    }

    @Test("Going back to one pane from an empty pane keeps the other pane, and drops the empty note")
    func backToOnePaneFromAnEmptyPane() {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)

        // Split and straight back: the note that was there is still there.
        store.setSplit(.sideBySide)
        #expect(store.notes.count == 4)
        store.setSplit(.single)
        #expect(store.paneNoteIDs == [notes[0].id])
        #expect(store.notes.count == 3)

        // The same from the first pane, when that is the empty one.
        store.setSplit(.stacked)
        store.select(notes[1].id)
        store.activatePane(0)
        let blank = store.createNote()
        #expect(store.paneNoteIDs == [blank.id, notes[1].id])
        store.setSplit(.single)
        #expect(store.paneNoteIDs == [notes[1].id])
        #expect(store.note(id: blank.id) == nil)
        #expect(store.notes.count == 3)
    }

    @Test("An empty note stays for as long as a pane shows it")
    func emptyNoteStaysWhileShown() throws {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        store.setSplit(.sideBySide)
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

    @Test("Deleting a pane's note moves that pane to a note the other pane does not show")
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
        store.setSplit(.sideBySide)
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

    @Test("Deleting the other pane's note leaves the pane being worked in alone")
    func deleteTheOtherPanesNote() {
        let (store, notes) = Self.splitStore()
        store.activatePane(0)

        store.deleteNote(id: notes[1].id)
        #expect(store.paneNoteIDs == [notes[0].id, notes[2].id])
        #expect(store.activePane == 0)
        #expect(store.selectedID == notes[0].id)
    }

    @Test("Deleting a note that both panes show moves them to different notes")
    func deleteANoteInBothPanes() {
        let (store, notes) = Self.splitStore()
        store.select(notes[0].id)
        #expect(store.paneNoteIDs == [notes[0].id, notes[0].id])

        // The pane being worked in, the second, gets first pick.
        store.deleteSelectedNote()
        #expect(store.paneNoteIDs == [notes[2].id, notes[1].id])
        #expect(store.notes.count == 2)
    }

    @Test("In a split, selecting nothing or a note that does not exist changes nothing")
    func selectingNothingInASplit() {
        let (store, notes) = Self.splitStore()

        store.select(nil)
        #expect(store.paneNoteIDs == [notes[0].id, notes[1].id])
        store.select(UUID())
        #expect(store.paneNoteIDs == [notes[0].id, notes[1].id])
        #expect(store.notes.count == 3)

        // With one pane, selecting nothing still empties it.
        store.setSplit(.single)
        store.select(nil)
        #expect(store.paneNoteIDs == [nil] as [Note.ID?])
        #expect(store.selectedID == nil)
        #expect(store.paneNotes.isEmpty)
    }

    @Test("Moving into a pane that is not there is ignored")
    func activatingAMissingPane() {
        let notes = Self.threeNotes()
        let store = NoteStore(notes: notes)
        store.activatePane(1)
        #expect(store.activePane == 0)

        store.setSplit(.sideBySide)
        store.activatePane(2)
        store.activatePane(-1)
        #expect(store.activePane == 1)
    }

    @Test("Splitting with no notes at all gives each pane an empty note of its own")
    func splittingWithNoNotes() throws {
        let store = NoteStore()
        #expect(store.paneNoteIDs == [nil] as [Note.ID?])

        store.setSplit(.stacked)
        let first = try #require(store.paneNoteIDs[0])
        let second = try #require(store.paneNoteIDs[1])
        #expect(first != second)
        #expect(store.notes.count == 2)

        store.setSplit(.single)
        #expect(store.paneNoteIDs == [second])
        #expect(store.notes.count == 1)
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

    @Test("With nothing remembered, there is one pane on the most recently edited note")
    func nothingRemembered() throws {
        let (_, _, newerID) = try launchWithTwoNotes()
        memory.values = [:]

        let relaunched = launch()
        #expect(relaunched.split == .single)
        #expect(relaunched.paneNoteIDs == [newerID])
        #expect(relaunched.notes.count == 2)
    }

    @Test("One pane comes back on the note it showed")
    func onePaneComesBack() throws {
        let (store, welcomeID, _) = try launchWithTwoNotes()
        store.select(welcomeID)

        let relaunched = launch()
        #expect(relaunched.split == .single)
        #expect(relaunched.paneNoteIDs == [welcomeID])
        #expect(relaunched.selectedID == welcomeID)
    }

    @Test("The split and each pane's note come back")
    func splitComesBack() throws {
        let (store, welcomeID, newerID) = try launchWithTwoNotes()
        store.setSplit(.stacked)
        store.select(welcomeID)
        #expect(store.paneNoteIDs == [newerID, welcomeID])
        #expect(memory.string(forKey: EditorSplit.storageKey) == "stacked")
        store.flush()

        let relaunched = launch()
        #expect(relaunched.split == .stacked)
        #expect(relaunched.paneNoteIDs == [newerID, welcomeID])
        #expect(relaunched.activePane == 0)
        #expect(relaunched.notes.count == 2)
    }

    @Test("The same note in both panes comes back in both")
    func sameNoteComesBack() throws {
        let (store, _, newerID) = try launchWithTwoNotes()
        store.setSplit(.sideBySide)
        store.select(newerID)
        store.flush()

        let relaunched = launch()
        #expect(relaunched.paneNoteIDs == [newerID, newerID])
        #expect(relaunched.notes.count == 2)
    }

    @Test("A second pane that was left empty comes back empty, and its note is never saved")
    func emptySecondPaneComesBackEmpty() throws {
        let (store, _, newerID) = try launchWithTwoNotes()
        store.setSplit(.sideBySide)
        let leftEmpty = try #require(store.paneNoteIDs[1])
        store.flush()
        #expect(!FileManager.default.fileExists(atPath: storage.fileURL(for: leftEmpty).path))

        let relaunched = launch()
        #expect(relaunched.split == .sideBySide)
        #expect(relaunched.paneNoteIDs[0] == newerID)
        let blankID = try #require(relaunched.paneNoteIDs[1])
        #expect(blankID != leftEmpty)
        #expect(relaunched.note(id: blankID)?.text == "")
        #expect(relaunched.notes.count == 3)

        relaunched.flush()
        #expect(!relaunched.hasUnsavedChanges)
        #expect(!FileManager.default.fileExists(atPath: storage.fileURL(for: blankID).path))
    }

    @Test("A first pane whose note is gone shows the most recent note that the other pane does not")
    func firstPaneFallsBack() throws {
        let (_, welcomeID, newerID) = try launchWithTwoNotes()
        memory.values = [
            EditorSplit.storageKey: "sideBySide",
            NoteStore.paneNotesKey: [UUID().uuidString, newerID.uuidString],
        ]

        let relaunched = launch()
        #expect(relaunched.split == .sideBySide)
        #expect(relaunched.paneNoteIDs == [welcomeID, newerID])
        #expect(relaunched.notes.count == 2)
    }

    @Test("A split remembered by a version that kept no note per pane opens with an empty second pane")
    func splitFromAnOlderVersion() throws {
        let (_, _, newerID) = try launchWithTwoNotes()
        memory.values = [EditorSplit.storageKey: "stacked"]

        let relaunched = launch()
        #expect(relaunched.split == .stacked)
        #expect(relaunched.paneNoteIDs[0] == newerID)
        let blankID = try #require(relaunched.paneNoteIDs[1])
        #expect(relaunched.note(id: blankID)?.text == "")
        #expect(relaunched.notes.count == 3)
    }

    @Test("Preferences that make no sense are ignored")
    func nonsenseIsIgnored() throws {
        let (_, _, newerID) = try launchWithTwoNotes()
        memory.values = [
            EditorSplit.storageKey: "diagonal",
            NoteStore.paneNotesKey: ["not a note", "", "three", "panes"],
        ]

        let relaunched = launch()
        #expect(relaunched.split == .single)
        #expect(relaunched.paneNoteIDs == [newerID])
    }

    @Test("Going back to one pane, and deleting a note, are remembered too")
    func laterChangesAreRemembered() throws {
        let (store, welcomeID, newerID) = try launchWithTwoNotes()
        store.setSplit(.sideBySide)
        store.select(welcomeID)
        store.setSplit(.single)
        #expect(memory.string(forKey: EditorSplit.storageKey) == "single")
        #expect(memory.stringArray(forKey: NoteStore.paneNotesKey) == [welcomeID.uuidString])

        store.deleteSelectedNote()
        #expect(memory.stringArray(forKey: NoteStore.paneNotesKey) == [newerID.uuidString])
        store.flush()

        let relaunched = launch()
        #expect(relaunched.paneNoteIDs == [newerID])
        #expect(relaunched.notes.count == 1)
    }
}
