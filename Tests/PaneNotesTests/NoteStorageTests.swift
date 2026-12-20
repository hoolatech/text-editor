import Foundation
import Testing
@testable import PaneNotes

/// Saving, loading and deleting notes, against real files in a throwaway folder.
@MainActor
@Suite("Saving and loading notes")
final class NoteStorageTests {
    private let folder: URL
    private let storage: NoteFileStorage

    init() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneNotesTests-\(UUID().uuidString)", isDirectory: true)
        // Deleted notes are removed outright here, so tests never fill the real Trash.
        storage = NoteFileStorage(
            directory: folder.appendingPathComponent("Notes", isDirectory: true),
            movesDeletedNotesToTrash: false
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A store on the test folder. The long delay means it only saves when a test calls `flush()`.
    private func makeStore(saveDelay: Duration = .seconds(3600)) -> NoteStore {
        NoteStore(storage: storage, saveDelay: saveDelay)
    }

    private func savedText(of id: Note.ID) -> String? {
        try? String(contentsOf: storage.fileURL(for: id), encoding: .utf8)
    }

    @Test("The first launch adds a welcome note, and only the first")
    func welcomeNoteOnFirstLaunchOnly() throws {
        let first = makeStore()
        #expect(first.notes.count == 1)
        #expect(first.storageProblem == nil)
        let welcome = try #require(first.notes.first)
        #expect(first.selectedID == welcome.id)
        #expect(savedText(of: welcome.id) == NoteStore.welcomeText)

        first.deleteNote(id: welcome.id)
        #expect(savedText(of: welcome.id) == nil)

        let second = makeStore()
        #expect(second.notes.isEmpty)
        #expect(second.storageProblem == nil)
    }

    @Test("Edits are written on flush and come back after a relaunch")
    func savesAndReloads() throws {
        let store = makeStore()
        let note = store.createNote()
        store.updateText("Groceries\nMilk, eggs", for: note.id)
        #expect(store.hasUnsavedChanges)
        #expect(savedText(of: note.id) == nil)

        store.flush()
        #expect(!store.hasUnsavedChanges)
        #expect(savedText(of: note.id) == "Groceries\nMilk, eggs")

        let relaunched = makeStore()
        let reloaded = try #require(relaunched.note(id: note.id))
        #expect(reloaded.text == "Groceries\nMilk, eggs")
        #expect(reloaded.title == "Groceries")
        #expect(relaunched.notes.count == 2)
    }

    @Test("Notes save on their own shortly after an edit")
    func autosavesAfterDelay() async throws {
        let store = makeStore(saveDelay: .milliseconds(50))
        let note = store.createNote()
        store.updateText("Typed and left alone", for: note.id)
        #expect(savedText(of: note.id) == nil)

        let deadline = ContinuousClock.now + .seconds(10)
        while store.hasUnsavedChanges, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!store.hasUnsavedChanges)
        #expect(savedText(of: note.id) == "Typed and left alone")
    }

    @Test("Text in other languages and emoji survives a save")
    func keepsUnicodeText() throws {
        let text = "Café ☕️\n日本語のメモ\n👨‍👩‍👧‍👦 family"
        let store = makeStore()
        let note = store.createNote()
        store.updateText(text, for: note.id)
        store.flush()

        let reloaded = try #require(makeStore().note(id: note.id))
        #expect(reloaded.text == text)
    }

    @Test("A note keeps its edit time across a relaunch")
    func keepsModifiedDate() throws {
        let edited = Date(timeIntervalSince1970: 1_600_000_000)
        let note = Note(text: "Old note", modified: edited)
        try storage.save(note)

        let loaded = try storage.loadNotes()
        let reloaded = try #require(loaded.first(where: { $0.id == note.id }))
        #expect(abs(reloaded.modified.timeIntervalSince(edited)) < 1)
    }

    @Test("Deleting a note removes its file")
    func deleteRemovesFile() {
        let store = makeStore()
        let note = store.createNote()
        store.updateText("Short-lived", for: note.id)
        store.flush()
        #expect(savedText(of: note.id) == "Short-lived")

        store.deleteNote(id: note.id)
        #expect(store.note(id: note.id) == nil)
        #expect(savedText(of: note.id) == nil)
        #expect(makeStore().note(id: note.id) == nil)
    }

    @Test("A note deleted before its first save is never written")
    func deleteBeforeFirstSave() {
        let store = makeStore()
        let note = store.createNote()
        store.updateText("Never saved", for: note.id)
        store.deleteNote(id: note.id)
        store.flush()
        #expect(!store.hasUnsavedChanges)
        #expect(savedText(of: note.id) == nil)
    }

    @Test("A note with nothing in it is not kept")
    func emptyNotesAreNotSaved() {
        let store = makeStore()
        let empty = store.createNote()
        store.flush()
        #expect(savedText(of: empty.id) == nil)
        #expect(makeStore().note(id: empty.id) == nil)
    }

    @Test("Clearing a saved note removes its file")
    func clearedNoteIsNotKept() {
        let store = makeStore()
        let note = store.createNote()
        store.updateText("Soon to be cleared", for: note.id)
        store.flush()
        #expect(savedText(of: note.id) == "Soon to be cleared")

        store.updateText("", for: note.id)
        store.flush()
        #expect(!store.hasUnsavedChanges)
        #expect(savedText(of: note.id) == nil)
        #expect(makeStore().note(id: note.id) == nil)
    }

    @Test("A saved note that is emptied and then left behind loses its file")
    func emptiedNoteLeftBehindIsRemoved() {
        let store = makeStore()
        let welcomeID = store.selectedID
        let note = store.createNote()
        store.updateText("Written, then wiped", for: note.id)
        store.flush()
        #expect(savedText(of: note.id) == "Written, then wiped")

        store.updateText("", for: note.id)
        store.select(welcomeID)
        #expect(store.note(id: note.id) == nil)
        #expect(store.notes.count == 1)

        store.flush()
        #expect(!store.hasUnsavedChanges)
        #expect(savedText(of: note.id) == nil)
        #expect(makeStore().note(id: note.id) == nil)
    }

    @Test("A blank note that is left behind was never on disk")
    func blankNoteLeftBehind() {
        let store = makeStore()
        let welcomeID = store.selectedID
        let blank = store.createNote()

        store.select(welcomeID)
        #expect(store.note(id: blank.id) == nil)

        store.flush()
        #expect(!store.hasUnsavedChanges)
        #expect(savedText(of: blank.id) == nil)
        #expect(makeStore().notes.count == 1)
    }

    @Test("Files that are not notes are left alone")
    func ignoresOtherFiles() throws {
        _ = makeStore()  // Creates the folder and the welcome note.
        let stray = storage.directory.appendingPathComponent("shopping list.txt", isDirectory: false)
        try Data("not a note".utf8).write(to: stray)

        let store = makeStore()
        #expect(store.notes.count == 1)
        #expect(store.storageProblem == nil)
        #expect(FileManager.default.fileExists(atPath: stray.path))
    }

    @Test("A failed save is reported, kept as unsaved, and retried")
    func failedSaveIsReportedAndRetried() throws {
        let store = makeStore()
        let note = store.createNote()
        store.updateText("Precious", for: note.id)

        // Put a plain file where the notes folder should be, so nothing can be written into it.
        let blocker = URL(fileURLWithPath: storage.directory.path, isDirectory: false)
        try FileManager.default.removeItem(at: storage.directory)
        try Data().write(to: blocker)

        store.flush()
        #expect(store.hasUnsavedChanges)
        #expect(store.storageProblem != nil)
        #expect(store.note(id: note.id)?.text == "Precious")

        try FileManager.default.removeItem(at: blocker)
        store.flush()
        #expect(!store.hasUnsavedChanges)
        #expect(savedText(of: note.id) == "Precious")
    }
}
