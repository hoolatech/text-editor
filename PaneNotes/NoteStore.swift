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

/// Holds every note, how the editor's panes are arranged, what each pane shows and the
/// search text, and keeps the notes saved.
@MainActor
@Observable
final class NoteStore {
    /// Something went wrong reading or writing notes. Shown to the person as an alert.
    struct StorageProblem: Equatable {
        var title: String
        var details: String
    }

    private(set) var notes: [Note]

    /// How the editor's panes are arranged, and the note each one shows. A pane that is
    /// alone can show no note. With more than one pane, every pane shows one.
    private(set) var paneLayout: PaneLayout

    /// The pane the person is working in. The sidebar's selection is this pane's note,
    /// and that is the note and the pane the commands act on.
    private(set) var activePaneID: Pane.ID

    /// Says whether a pane has room to be split in two. Whoever shows the panes sets this,
    /// because only they know how big each pane is. With nobody to ask, there is room.
    @ObservationIgnored var roomToSplit: ((Pane.ID, SplitDirection) -> Bool)?

    var searchText = ""
    var storageProblem: StorageProblem?

    // Requests from the menus to the window. Each one is a counter, and the view that
    // carries out the request acts whenever its counter changes.

    /// Asks for the insertion point to go into the pane the person is working in.
    private(set) var editorFocusRequests = 0
    /// Asks for the insertion point to go into the search field.
    private(set) var searchFocusRequests = 0

    /// The key the arrangement of panes, with each pane's note, is remembered under
    /// between launches.
    static let layoutKey = "editorLayout"
    /// The key the number of panes is kept under. The menus read it, to know whether
    /// there is a pane to close or to move to.
    static let paneCountKey = "editorPaneCount"
    /// The keys version 0.2 used: one split at most, and the note in each of its panes.
    /// They are read when there is nothing newer, and never written.
    static let earlierSplitKey = "editorSplit"
    static let earlierPaneNotesKey = "editorPaneNotes"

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
        let pane = Pane(noteID: Self.mostRecent(in: notes)?.id)
        self.paneLayout = .pane(pane)
        self.activePaneID = pane.id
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

        let layout = Self.rememberedLayout(in: defaults, notes: loaded)
        self.storage = storage
        self.defaults = defaults
        self.saveDelay = saveDelay
        self.notes = loaded
        self.paneLayout = layout
        // The person starts in the first pane.
        self.activePaneID = layout.panes[0].id
        self.storageProblem = problem
        fillEmptyPanes()
        rememberLayout()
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

    /// The panes in reading order: left before right, and top before bottom.
    var panes: [Pane] {
        paneLayout.panes
    }

    /// The note each pane shows, in reading order.
    var paneNoteIDs: [Note.ID?] {
        panes.map(\.noteID)
    }

    /// The note in the pane the person is working in, which is the one selected in the sidebar.
    var selectedID: Note.ID? {
        paneLayout.pane(id: activePaneID)?.noteID
    }

    /// The notes the panes show, in reading order. A pane with no note is left out.
    var paneNotes: [Note] {
        paneNoteIDs.compactMap { id in
            id.flatMap { note(id: $0) }
        }
    }

    /// True when there is more than one pane, so that one can be closed.
    var hasSeveralPanes: Bool {
        panes.count > 1
    }

    /// True while some edits have not reached the disk yet.
    var hasUnsavedChanges: Bool {
        !unsavedIDs.isEmpty
    }

    // MARK: Selecting

    /// Shows a note in the pane the person is working in. Moving to a note drops any note
    /// that was left with nothing in it and that no pane shows, as Notes does.
    ///
    /// Selecting nothing empties a pane that is alone. With more than one pane it changes
    /// nothing, because each of them shows a note.
    func select(_ id: Note.ID?) {
        guard let id else {
            if !hasSeveralPanes {
                paneLayout = paneLayout.showing(nil, inPane: activePaneID)
                rememberLayout()
            }
            return
        }
        guard notes.contains(where: { $0.id == id }) else { return }
        paneLayout = paneLayout.showing(id, inPane: activePaneID)
        discardEmptyNotes()
        rememberLayout()
    }

    /// Drops every note that has nothing in it and that no pane shows.
    private func discardEmptyNotes() {
        let shown = paneNoteIDs
        let discarded = notes.filter { $0.text.isEmpty && !shown.contains($0.id) }.map(\.id)
        guard !discarded.isEmpty else { return }
        notes.removeAll { discarded.contains($0.id) }
        if storage != nil {
            // A note that was saved and then emptied still has a file. The next save removes it.
            unsavedIDs.formUnion(discarded)
            scheduleSave()
        }
    }

    // MARK: Panes

    /// Splits the pane the person is working in, side by side or one above the other.
    ///
    /// The pane keeps its note and becomes the first half. The second half is a new pane on
    /// a new, empty note, and the person carries on in it. Either half can be split again.
    /// - Returns: False when the pane is too small to be split, and nothing has changed.
    @discardableResult
    func splitActivePane(_ direction: SplitDirection) -> Bool {
        guard roomToSplit?(activePaneID, direction) ?? true else { return false }

        let blank = Note()
        notes.append(blank)
        let newPane = Pane(noteID: blank.id)
        paneLayout = paneLayout.splitting(activePaneID, direction, adding: newPane)
        // A pane that was alone may have had no note. Now that it has company, it gets one.
        fillEmptyPanes()
        activePaneID = newPane.id
        focusEditor()
        rememberLayout()
        return true
    }

    /// Closes the pane the person is working in. The other half of its split takes over the
    /// space, and the person carries on in the pane next to where the closed one was.
    /// The last pane cannot be closed.
    func closeActivePane() {
        closePane(activePaneID)
    }

    /// Closes a pane. Its note stays in the list, unless there is nothing in it and no
    /// other pane shows it.
    func closePane(_ id: Pane.ID) {
        guard let (remaining, neighbour) = paneLayout.removing(id) else { return }
        paneLayout = remaining
        if activePaneID == id {
            activePaneID = neighbour
        }
        discardEmptyNotes()
        focusEditor()
        rememberLayout()
    }

    /// Goes back to one pane: the one the person is working in.
    func closeOtherPanes() {
        guard hasSeveralPanes, let kept = paneLayout.pane(id: activePaneID) else { return }
        paneLayout = .pane(kept)
        discardEmptyNotes()
        focusEditor()
        rememberLayout()
    }

    /// Notes that the person has moved into a pane, by clicking in it or from the keyboard.
    func activatePane(_ id: Pane.ID) {
        guard id != activePaneID, paneLayout.pane(id: id) != nil else { return }
        activePaneID = id
    }

    /// Moves the person to the next pane in reading order, and from the last pane back to
    /// the first. With one pane, the insertion point goes into it.
    func activateNextPane() {
        stepActivePane(by: 1)
    }

    /// Moves the person to the pane before this one, and from the first pane to the last.
    func activatePreviousPane() {
        stepActivePane(by: -1)
    }

    private func stepActivePane(by step: Int) {
        let all = panes
        guard let index = all.firstIndex(where: { $0.id == activePaneID }) else { return }
        activePaneID = all[(index + step + all.count) % all.count].id
        focusEditor()
    }

    /// With more than one pane every pane shows a note, so a pane with nothing to show gets
    /// a new, empty one.
    private func fillEmptyPanes() {
        let all = panes
        guard all.count > 1 else { return }
        for pane in all where pane.noteID == nil {
            let blank = Note()
            notes.append(blank)
            paneLayout = paneLayout.showing(blank.id, inPane: pane.id)
        }
    }

    /// Remembers the arrangement of panes and what each one shows, for the next launch.
    private func rememberLayout() {
        guard let defaults else { return }
        defaults.set(paneLayout.saved, forKey: Self.layoutKey)
        defaults.set(panes.count, forKey: Self.paneCountKey)
    }

    /// The arrangement of panes the app was left in, as far as it still makes sense.
    private static func rememberedLayout(in defaults: ArrangementMemory?, notes: [Note]) -> PaneLayout {
        var layout = savedLayout(in: defaults) ?? .pane(Pane())

        // A pane only gets its note back if the note still exists.
        for pane in layout.panes {
            if let id = pane.noteID, !notes.contains(where: { $0.id == id }) {
                layout = layout.showing(nil, inPane: pane.id)
            }
        }

        // Otherwise the first pane shows the most recently edited note that no pane shows.
        // Any other pane with nothing to show is filled with a new, empty note afterwards.
        let panes = layout.panes
        if let first = panes.first, first.noteID == nil {
            let shown = panes.compactMap(\.noteID)
            let fallback = mostRecent(in: notes.filter { !shown.contains($0.id) })
            layout = layout.showing(fallback?.id, inPane: first.id)
        }
        return layout
    }

    /// The arrangement as it was written down, before checking it against the notes.
    private static func savedLayout(in defaults: ArrangementMemory?) -> PaneLayout? {
        guard let defaults else { return nil }
        if let saved = defaults.string(forKey: layoutKey), let layout = PaneLayout(saved: saved) {
            return layout
        }

        // What version 0.2 remembered: one pane, or two, and the note in each.
        let noteIDs = (defaults.stringArray(forKey: earlierPaneNotesKey) ?? []).map { UUID(uuidString: $0) }
        let first = Pane(noteID: noteIDs.first ?? nil)
        let earlierSplit = defaults.string(forKey: earlierSplitKey) ?? ""
        guard let direction = SplitDirection(rawValue: earlierSplit) else { return .pane(first) }
        let second = Pane(noteID: noteIDs.count > 1 ? noteIDs[1] : nil)
        return .split(PaneSplit(direction: direction, first: .pane(first), second: .pane(second)))
    }

    // MARK: Requests from the menus

    func focusEditor() {
        editorFocusRequests += 1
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
        paneLayout = paneLayout.showing(created.id, inPane: activePaneID)
        discardEmptyNotes()
        rememberLayout()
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

        // The pane the person is working in gets first pick of what to show instead, and
        // then the others in reading order.
        let visible = visibleNotes
        let showing = panes.filter { $0.noteID == id }
        let inOrder = showing.filter { $0.id == activePaneID } + showing.filter { $0.id != activePaneID }
        for pane in inOrder {
            let replacement = neighbour(of: id, in: visible, forPane: pane.id)
            paneLayout = paneLayout.showing(replacement, inPane: pane.id)
        }
        notes.removeAll { $0.id == id }
        unsavedIDs.remove(id)
        fillEmptyPanes()
        rememberLayout()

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
    private func neighbour(of id: Note.ID, in visible: [Note], forPane pane: Pane.ID) -> Note.ID? {
        guard let index = visible.firstIndex(where: { $0.id == id }) else { return nil }
        let shownElsewhere = panes.filter { $0.id != pane }.compactMap(\.noteID)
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
        • Use the split buttons in the toolbar, or press ⌘\\, to split the pane you are in and work on several notes at once.
        • Press ⌘+ or ⌘- to make the text bigger or smaller.
        • Select a note and press Delete, or use the trash button, to remove it. Deleted notes go to the Trash.
        """
}
