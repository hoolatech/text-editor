import Foundation
import Observation

/// Holds every note plus the window's selection and search text, and keeps the notes saved.
@MainActor
@Observable
final class NoteStore {
    /// Something went wrong reading or writing notes. Shown to the person as an alert.
    struct StorageProblem: Equatable {
        var title: String
        var details: String
    }

    private(set) var notes: [Note]
    private(set) var selectedID: Note.ID?
    var searchText = ""
    var storageProblem: StorageProblem?

    // Requests from the menus to the window. Each one is a counter, and the view that
    // carries out the request acts whenever its counter changes.

    /// Asks for the insertion point to go into the editor.
    private(set) var editorFocusRequests = 0
    /// Asks for the insertion point to move to the editor's other pane.
    private(set) var paneSwitchRequests = 0
    /// Asks for the insertion point to go into the search field.
    private(set) var searchFocusRequests = 0

    private let storage: NoteFileStorage?
    private let saveDelay: Duration
    @ObservationIgnored private var unsavedIDs: Set<Note.ID> = []
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var hasReportedSaveFailure = false

    /// A store that keeps its notes in memory only.
    init(notes: [Note] = []) {
        self.storage = nil
        self.saveDelay = .zero
        self.notes = notes
        self.selectedID = Self.mostRecent(in: notes)?.id
    }

    /// A store that loads its notes from `storage` and saves every change back to it.
    /// - Parameter saveDelay: How long after an edit the note is written to disk.
    init(storage: NoteFileStorage, saveDelay: Duration = .milliseconds(500)) {
        let isFirstLaunch = !storage.directoryExists
        var loaded: [Note] = []
        var problem: StorageProblem?
        do {
            loaded = try storage.loadNotes()
            if isFirstLaunch {
                let welcome = Note(text: Self.welcomeText)
                try storage.save(welcome)
                loaded.append(welcome)
            }
        } catch {
            problem = StorageProblem(
                title: "Your saved notes couldn’t be opened",
                details: error.localizedDescription
            )
        }

        self.storage = storage
        self.saveDelay = saveDelay
        self.notes = loaded
        self.selectedID = Self.mostRecent(in: loaded)?.id
        self.storageProblem = problem
    }

    // MARK: Reading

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

    /// True while some edits have not reached the disk yet.
    var hasUnsavedChanges: Bool {
        !unsavedIDs.isEmpty
    }

    // MARK: Selecting

    /// Selects a note, or none. Moving to a note drops any other note that was left
    /// with nothing in it, as Notes does.
    func select(_ id: Note.ID?) {
        selectedID = id
        if let id {
            discardEmptyNotes(except: id)
        }
    }

    private func discardEmptyNotes(except keptID: Note.ID) {
        let discarded = notes.filter { $0.text.isEmpty && $0.id != keptID }.map(\.id)
        guard !discarded.isEmpty else { return }
        notes.removeAll { discarded.contains($0.id) }
        if storage != nil {
            // A note that was saved and then emptied still has a file. The next save removes it.
            unsavedIDs.formUnion(discarded)
            scheduleSave()
        }
    }

    // MARK: Requests from the menus

    func focusEditor() {
        editorFocusRequests += 1
    }

    func switchPane() {
        paneSwitchRequests += 1
    }

    func focusSearch() {
        searchFocusRequests += 1
    }

    // MARK: Editing

    /// Starts a new note and selects it. If the selected note is still empty, that one is reused.
    @discardableResult
    func createNote() -> Note {
        searchText = ""
        if let id = selectedID, let current = note(id: id), current.text.isEmpty {
            // Already on a blank note: use it, and make sure typing goes into it.
            focusEditor()
            return current
        }
        let created = Note()
        notes.append(created)
        select(created.id)
        return created
    }

    func updateText(_ text: String, for id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }),
              notes[index].text != text else { return }
        notes[index].text = text
        notes[index].modified = Date()
        if storage != nil {
            unsavedIDs.insert(id)
            scheduleSave()
        }
    }

    /// Deletes a note. If it was selected, the selection moves to its neighbour in the list.
    func deleteNote(id: Note.ID) {
        guard notes.contains(where: { $0.id == id }) else { return }

        if selectedID == id {
            let visible = visibleNotes
            let remaining = visible.filter { $0.id != id }
            if let index = visible.firstIndex(where: { $0.id == id }), !remaining.isEmpty {
                selectedID = remaining[min(index, remaining.count - 1)].id
            } else {
                selectedID = nil
            }
        }
        notes.removeAll { $0.id == id }
        unsavedIDs.remove(id)

        do {
            try storage?.delete(id: id)
        } catch {
            storageProblem = StorageProblem(
                title: "The note couldn’t be deleted",
                details: error.localizedDescription
            )
        }
    }

    func deleteSelectedNote() {
        if let id = selectedID {
            deleteNote(id: id)
        }
    }

    // MARK: Saving

    /// Writes every unsaved change to disk now. A note with nothing in it is not kept on disk.
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        guard let storage else { return }

        var failure: Error?
        for id in Array(unsavedIDs) {
            do {
                if let current = note(id: id), !current.text.isEmpty {
                    try storage.save(current)
                } else {
                    try storage.remove(id: id)
                }
                unsavedIDs.remove(id)
            } catch {
                failure = error
            }
        }

        if let failure {
            // Say so once, not on every retry.
            if !hasReportedSaveFailure {
                hasReportedSaveFailure = true
                storageProblem = StorageProblem(
                    title: "Your notes couldn’t be saved",
                    details: failure.localizedDescription
                        + "\n\nPaneNotes will try again when you next edit a note, switch apps or quit."
                )
            }
        } else {
            hasReportedSaveFailure = false
        }
    }

    /// Saves shortly after the first unsaved edit. Edits made while a save is already
    /// due ride along with it, so steady typing is written about once per `saveDelay`.
    private func scheduleSave() {
        guard pendingSave == nil else { return }
        let delay = saveDelay
        pendingSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private static func mostRecent(in notes: [Note]) -> Note? {
        notes.max { $0.modified < $1.modified }
    }

    static let welcomeText = """
        Welcome to PaneNotes
        A simple, local, plain-text notes app.

        • Press ⌘N or click the pencil button to start a new note.
        • The first line of a note becomes its title.
        • Notes save on their own as you type.
        • Use the search field in the sidebar to find a note.
        • Use the pane buttons in the toolbar, or press ⌘\\, to split a note in two and see two parts of it at once.
        • Press ⌘+ or ⌘- to make the text bigger or smaller.
        • Select a note and press Delete, or use the trash button, to remove it. Deleted notes go to the Trash.
        """
}
