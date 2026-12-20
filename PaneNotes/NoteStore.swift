import Foundation
import Observation

/// Holds every note plus the window's selection and search text.
/// Notes live in memory for now; saving to disk comes in the next step.
@Observable
final class NoteStore {
    private(set) var notes: [Note]
    var selectedID: Note.ID?
    var searchText = ""

    init(notes: [Note] = NoteStore.welcomeNotes) {
        self.notes = notes
        self.selectedID = notes.max { $0.modified < $1.modified }?.id
    }

    /// All notes, most recently edited first.
    var sortedNotes: [Note] {
        notes.sorted { $0.modified > $1.modified }
    }

    /// The notes to show in the sidebar for the current search text.
    var visibleNotes: [Note] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sortedNotes }
        return sortedNotes.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    func note(id: Note.ID) -> Note? {
        notes.first { $0.id == id }
    }

    @discardableResult
    func createNote() -> Note {
        let note = Note()
        notes.append(note)
        searchText = ""
        selectedID = note.id
        return note
    }

    func updateText(_ text: String, for id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }),
              notes[index].text != text else { return }
        notes[index].text = text
        notes[index].modified = .now
    }

    /// Deletes a note. If it was selected, the selection moves to its neighbour in the list.
    func deleteNote(id: Note.ID) {
        let visible = visibleNotes
        var nextSelection = selectedID
        if selectedID == id {
            if let index = visible.firstIndex(where: { $0.id == id }) {
                let remaining = visible.filter { $0.id != id }
                nextSelection = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
            } else {
                nextSelection = nil
            }
        }
        notes.removeAll { $0.id == id }
        selectedID = nextSelection
    }

    func deleteSelectedNote() {
        if let id = selectedID {
            deleteNote(id: id)
        }
    }

    static var welcomeNotes: [Note] {
        [
            Note(text: """
            Welcome to PaneNotes
            A simple, local, plain-text notes app.

            • Press ⌘N or click the pencil button to start a new note.
            • The first line of a note becomes its title.
            • Use the search field in the sidebar to find a note.
            • Select a note and press Delete, or use the trash button, to remove it.
            """)
        ]
    }
}
