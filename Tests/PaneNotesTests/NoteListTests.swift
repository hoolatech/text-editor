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

        store.select(notes[1].id)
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

    @Test("Moving to another note drops a note that was left empty")
    func leavingAnEmptyNoteDropsIt() {
        let kept = Note(text: "Kept")
        let store = NoteStore(notes: [kept])
        let blank = store.createNote()
        #expect(store.notes.count == 2)
        #expect(store.selectedID == blank.id)

        store.select(kept.id)
        #expect(store.notes.map(\.id) == [kept.id])
        #expect(store.selectedID == kept.id)
    }

    @Test("Selecting nothing keeps an empty note, and the next note selected tidies it away")
    func deselectingKeepsAnEmptyNote() {
        let kept = Note(text: "Kept")
        let store = NoteStore(notes: [kept])
        let blank = store.createNote()

        store.select(nil)
        #expect(store.notes.count == 2)

        // The note being selected is never the one dropped.
        store.select(blank.id)
        #expect(store.notes.count == 2)

        store.select(nil)
        store.select(kept.id)
        #expect(store.notes.map(\.id) == [kept.id])
    }

    @Test("A new note takes the place of an empty one left unselected")
    func newNoteDropsStrayEmptyNotes() {
        let kept = Note(text: "Kept")
        let store = NoteStore(notes: [kept])
        let blank = store.createNote()
        store.select(nil)

        let created = store.createNote()
        #expect(created.id != blank.id)
        #expect(Set(store.notes.map(\.id)) == [kept.id, created.id])
        #expect(store.selectedID == created.id)
    }

    @Test("Asking for a new note on a blank one puts the insertion point in the editor")
    func newNoteOnBlankNoteFocusesTheEditor() {
        let store = NoteStore()
        store.createNote()
        let before = store.editorFocusRequests
        store.createNote()
        #expect(store.editorFocusRequests == before + 1)
        #expect(store.notes.count == 1)
    }

    @Test("The text size steps through a fixed list and stops at both ends")
    func textSizeSteps() {
        #expect(EditorTextSize.bigger(than: 14) == 15)
        #expect(EditorTextSize.smaller(than: 14) == 13)
        #expect(EditorTextSize.bigger(than: 16) == 18)
        #expect(EditorTextSize.smaller(than: 18) == 16)
        // A size that is not in the list joins it at the next step.
        #expect(EditorTextSize.bigger(than: 17) == 18)
        #expect(EditorTextSize.smaller(than: 17) == 16)
        #expect(EditorTextSize.bigger(than: EditorTextSize.largest) == EditorTextSize.largest)
        #expect(EditorTextSize.smaller(than: EditorTextSize.smallest) == EditorTextSize.smallest)

        #expect(EditorTextSize.clamped(500) == EditorTextSize.largest)
        #expect(EditorTextSize.clamped(1) == EditorTextSize.smallest)
        #expect(EditorTextSize.clamped(.nan) == EditorTextSize.standard)
        #expect(EditorTextSize.sizes.contains(EditorTextSize.standard))
        #expect(EditorTextSize.sizes == EditorTextSize.sizes.sorted())
    }
}
