import Foundation
import Testing
@testable import PaneNotes

/// The behaviour of the notes list, with notes kept in memory.
@MainActor
@Suite("Notes list")
struct NoteListTests {
    @Test("Title and preview come from the first lines with text")
    func titleAndPreview() {
        let note = Note(text: "\n  Shopping  \n\nMilk\nEggs")
        #expect(note.title == "Shopping")
        #expect(note.preview == "Milk")

        #expect(Note().title == "New Note")
        #expect(Note(text: "Only a title").preview == "No additional text")
    }

    @Test("Notes are listed most recently edited first")
    func sortsByEditTime() {
        let now = Date()
        let older = Note(text: "Older", modified: now.addingTimeInterval(-60))
        let newer = Note(text: "Newer", modified: now)
        let store = NoteStore(notes: [older, newer])
        #expect(store.sortedNotes.map(\.title) == ["Newer", "Older"])
        #expect(store.selectedID == newer.id)

        store.updateText("Older, just edited", for: older.id)
        #expect(store.sortedNotes.first?.id == older.id)
    }

    @Test("Search matches text anywhere in a note, ignoring case")
    func search() {
        let store = NoteStore(notes: [
            Note(text: "Call the plumber"),
            Note(text: "Recipe\nPLUM jam"),
        ])
        store.searchText = "plum"
        #expect(store.visibleNotes.count == 2)

        store.searchText = "  jam "
        #expect(store.visibleNotes.map(\.title) == ["Recipe"])

        store.searchText = "nothing like this"
        #expect(store.visibleNotes.isEmpty)
    }

    @Test("Asking for a new note while on an empty one reuses it")
    func newNoteReusesEmptyNote() {
        let store = NoteStore()
        let first = store.createNote()
        let second = store.createNote()
        #expect(first.id == second.id)
        #expect(store.notes.count == 1)
        #expect(store.selectedID == first.id)

        store.updateText("Now it has text", for: first.id)
        let third = store.createNote()
        #expect(third.id != first.id)
        #expect(store.notes.count == 2)
        #expect(store.selectedID == third.id)
    }

    @Test("Deleting the selected note selects its neighbour")
    func deleteSelectsNeighbour() {
        let now = Date()
        let notes = (0..<3).map { index in
            Note(text: "Note \(index)", modified: now.addingTimeInterval(Double(-index)))
        }
        let store = NoteStore(notes: notes)  // Listed as Note 0, Note 1, Note 2.

        store.selectedID = notes[1].id
        store.deleteSelectedNote()
        #expect(store.selectedID == notes[2].id)

        store.deleteSelectedNote()
        #expect(store.selectedID == notes[0].id)

        store.deleteSelectedNote()
        #expect(store.selectedID == nil)
        #expect(store.notes.isEmpty)
    }

    @Test("Deleting another note leaves the selection alone")
    func deleteUnselectedKeepsSelection() {
        let kept = Note(text: "Kept")
        let removed = Note(text: "Removed", modified: Date().addingTimeInterval(-60))
        let store = NoteStore(notes: [kept, removed])
        #expect(store.selectedID == kept.id)

        store.deleteNote(id: removed.id)
        #expect(store.selectedID == kept.id)
        #expect(store.notes.map(\.id) == [kept.id])
    }
}
