import Foundation
import Observation

/// Where the arrangement of panes is remembered between launches. The app's preferences
/// are the real one. Tests use one that lives in memory.
protocol ArrangementMemory: AnyObject {
    func string(forKey defaultName: String) -> String?
    func stringArray(forKey defaultName: String) -> [String]?
    func set(_ value: Any?, forKey defaultName: String)
}

extension UserDefaults: ArrangementMemory {}

/// Holds every note, what each pane of the editor shows and the search text, and keeps
/// the notes saved.
@MainActor
@Observable
final class NoteStore {
    /// Something went wrong reading or writing notes. Shown to the person as an alert.
    struct StorageProblem: Equatable {
        var title: String
        var details: String
    }

    private(set) var notes: [Note]

    /// How the editor is arranged: one pane, or two side by side or stacked.
    private(set) var split: EditorSplit

    /// The note each pane shows: one entry for a single pane, two for a split.
    /// A single pane can show no note. In a split, every pane shows one.
    private(set) var paneNoteIDs: [Note.ID?]

    /// The pane the person is working in. The sidebar's selection is this pane's note,
    /// and that is the note the commands act on.
    private(set) var activePane: Int

    var searchText = ""
    var storageProblem: StorageProblem?

    // Requests from the menus to the window. Each one is a counter, and the view that
    // carries out the request acts whenever its counter changes.

    /// Asks for the insertion point to go into the pane the person is working in.
    private(set) var editorFocusRequests = 0
    /// Asks for the insertion point to move to the editor's other pane.
    private(set) var paneSwitchRequests = 0
    /// Asks for the insertion point to go into the search field.
    private(set) var searchFocusRequests = 0

    /// The key each pane's note is remembered under between launches.
    static let paneNotesKey = "editorPaneNotes"

    private let storage: NoteFileStorage?
    private let defaults: ArrangementMemory?
    private let saveDelay: Duration
    @ObservationIgnored private var unsavedIDs: Set<Note.ID> = []
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var hasReportedSaveFailure = false

    /// A store that keeps its notes in memory only, and starts with one pane.
    init(notes: [Note] = []) {
        self.storage = nil
        self.defaults = nil
        self.saveDelay = .zero
        self.notes = notes
        self.split = .single
        self.paneNoteIDs = [Self.mostRecent(in: notes)?.id]
        self.activePane = 0
    }

    /// A store that loads its notes from `storage` and saves every change back to it.
    /// - Parameters:
    ///   - saveDelay: How long after an edit the note is written to disk.
    ///   - defaults: Where the arrangement of panes is remembered between launches.
    ///     With none, the store starts with one pane and remembers nothing.
    init(
        storage: NoteFileStorage,
        saveDelay: Duration = .milliseconds(500),
        defaults: ArrangementMemory? = nil
    ) {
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

        let arrangement = Self.rememberedArrangement(in: defaults, notes: loaded)
        self.storage = storage
        self.defaults = defaults
        self.saveDelay = saveDelay
        self.notes = loaded
        self.split = arrangement.split
        self.paneNoteIDs = arrangement.paneNoteIDs
        self.activePane = 0
        self.storageProblem = problem
        fillEmptyPanes()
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

    /// The note in the pane the person is working in, which is the one selected in the sidebar.
    var selectedID: Note.ID? {
        paneNoteIDs[activePane]
    }

    /// The notes the panes show, in the order of the panes. A pane with no note is left out.
    var paneNotes: [Note] {
        paneNoteIDs.compactMap { id in
            id.flatMap { note(id: $0) }
        }
    }

    /// True while some edits have not reached the disk yet.
    var hasUnsavedChanges: Bool {
        !unsavedIDs.isEmpty
    }

    // MARK: Selecting

    /// Shows a note in the pane the person is working in. Moving to a note drops any note
    /// that was left with nothing in it and that no pane shows, as Notes does.
    ///
    /// Selecting nothing empties a single pane. In a split it changes nothing, because
    /// every pane of a split shows a note.
    func select(_ id: Note.ID?) {
        guard let id else {
            if split == .single {
                paneNoteIDs[0] = nil
                rememberPaneNotes()
            }
            return
        }
        guard notes.contains(where: { $0.id == id }) else { return }
        paneNoteIDs[activePane] = id
        discardEmptyNotes()
        rememberPaneNotes()
    }

    /// Drops every note that has nothing in it and that no pane shows.
    private func discardEmptyNotes() {
        let discarded = notes.filter { $0.text.isEmpty && !paneNoteIDs.contains($0.id) }.map(\.id)
        guard !discarded.isEmpty else { return }
        notes.removeAll { discarded.contains($0.id) }
        if storage != nil {
            // A note that was saved and then emptied still has a file. The next save removes it.
            unsavedIDs.formUnion(discarded)
            scheduleSave()
        }
    }

    // MARK: Panes

    /// Shows the editor as one pane, or as two side by side or stacked.
    ///
    /// A second pane opens on a new, empty note, and the person carries on in it. Going
    /// back to one pane keeps the pane they were working in, unless that pane has nothing
    /// in it and the other one has.
    func setSplit(_ newSplit: EditorSplit) {
        guard newSplit != split else { return }
        let hadTwoPanes = split != .single
        split = newSplit
        defaults?.set(newSplit.rawValue, forKey: EditorSplit.storageKey)

        if newSplit == .single {
            let other = 1 - activePane
            let keepsOther = isEmpty(pane: activePane) && !isEmpty(pane: other)
            let kept = paneNoteIDs[keepsOther ? other : activePane]
            paneNoteIDs = [kept]
            activePane = 0
            discardEmptyNotes()
        } else if !hadTwoPanes {
            let first = paneNoteIDs[0]
            paneNoteIDs = [first, nil]
            fillEmptyPanes()
            activePane = 1
            focusEditor()
        }
        rememberPaneNotes()
    }

    /// Notes that the person has moved into a pane, by clicking in it or from the keyboard.
    func activatePane(_ pane: Int) {
        guard paneNoteIDs.indices.contains(pane), pane != activePane else { return }
        activePane = pane
    }

    /// True when a pane shows no note, or a note with nothing in it.
    private func isEmpty(pane: Int) -> Bool {
        guard let id = paneNoteIDs[pane], let shown = note(id: id) else { return true }
        return shown.text.isEmpty
    }

    /// In a split every pane shows a note, so a pane with nothing to show gets a new, empty one.
    private func fillEmptyPanes() {
        guard paneNoteIDs.count > 1 else { return }
        for pane in paneNoteIDs.indices where paneNoteIDs[pane] == nil {
            let blank = Note()
            notes.append(blank)
            paneNoteIDs[pane] = blank.id
        }
    }

    /// Remembers what each pane shows, for the next launch.
    private func rememberPaneNotes() {
        defaults?.set(paneNoteIDs.map { $0?.uuidString ?? "" }, forKey: Self.paneNotesKey)
    }

    /// The arrangement of panes the app was left in, as far as it still makes sense.
    private static func rememberedArrangement(
        in defaults: ArrangementMemory?,
        notes: [Note]
    ) -> (split: EditorSplit, paneNoteIDs: [Note.ID?]) {
        let rememberedSplit = defaults?.string(forKey: EditorSplit.storageKey) ?? ""
        let split = EditorSplit(rawValue: rememberedSplit) ?? .single
        let paneCount = split == .single ? 1 : 2

        // A pane only gets its note back if the note still exists.
        let remembered = defaults?.stringArray(forKey: paneNotesKey) ?? []
        var paneNoteIDs: [Note.ID?] = []
        for pane in 0..<paneCount {
            var id: Note.ID?
            if pane < remembered.count, let rememberedID = UUID(uuidString: remembered[pane]),
               notes.contains(where: { $0.id == rememberedID }) {
                id = rememberedID
            }
            paneNoteIDs.append(id)
        }

        // Otherwise the first pane shows the most recently edited note that no pane shows.
        // A second pane with nothing to show is filled with a new, empty note afterwards.
        if paneNoteIDs[0] == nil {
            let shown = paneNoteIDs.compactMap { $0 }
            paneNoteIDs[0] = mostRecent(in: notes.filter { !shown.contains($0.id) })?.id
        }
        return (split, paneNoteIDs)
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

    /// Starts a new note in the pane the person is working in, ready to type in.
    /// If that pane's note is still empty, that one is reused.
    @discardableResult
    func createNote() -> Note {
        searchText = ""
        focusEditor()
        if let id = selectedID, let current = note(id: id), current.text.isEmpty {
            return current
        }
        let created = Note()
        notes.append(created)
        paneNoteIDs[activePane] = created.id
        discardEmptyNotes()
        rememberPaneNotes()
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

    /// Deletes a note. A pane that showed it moves to its neighbour in the list.
    func deleteNote(id: Note.ID) {
        guard notes.contains(where: { $0.id == id }) else { return }

        // The pane the person is working in gets first pick of what to show instead.
        let visible = visibleNotes
        let panes = [activePane] + paneNoteIDs.indices.filter { $0 != activePane }
        for pane in panes where paneNoteIDs[pane] == id {
            let replacement = neighbour(of: id, in: visible, forPane: pane)
            paneNoteIDs[pane] = replacement
        }
        notes.removeAll { $0.id == id }
        unsavedIDs.remove(id)
        fillEmptyPanes()
        rememberPaneNotes()

        do {
            try storage?.delete(id: id)
        } catch {
            storageProblem = StorageProblem(
                title: "The note couldn’t be deleted",
                details: error.localizedDescription
            )
        }
    }

    /// The note a pane moves to when its note is deleted: the one that takes the deleted
    /// note's place in the list. Notes that another pane shows are passed over, so the
    /// panes do not end up on the same note.
    private func neighbour(of id: Note.ID, in visible: [Note], forPane pane: Int) -> Note.ID? {
        guard let index = visible.firstIndex(where: { $0.id == id }) else { return nil }
        let shownElsewhere = paneNoteIDs.indices.filter { $0 != pane }.compactMap { paneNoteIDs[$0] }
        func isCandidate(_ note: Note) -> Bool {
            note.id != id && !shownElsewhere.contains(note.id)
        }

        let candidates = visible.filter(isCandidate)
        guard !candidates.isEmpty else { return nil }
        let position = visible[..<index].filter(isCandidate).count
        return candidates[min(position, candidates.count - 1)].id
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
        • Use the pane buttons in the toolbar, or press ⌘\\, to open a second pane and work on two notes at once.
        • Press ⌘+ or ⌘- to make the text bigger or smaller.
        • Select a note and press Delete, or use the trash button, to remove it. Deleted notes go to the Trash.
        """
}
