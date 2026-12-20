import Foundation

/// Keeps each note as a plain UTF-8 text file named `<note id>.txt` in one folder.
struct NoteFileStorage {
    let directory: URL

    /// When true, a note the person deletes goes to the Trash, so it can be put back from Finder.
    var movesDeletedNotesToTrash = true

    /// `~/Library/Application Support/PaneNotes/Notes`
    static var standard: NoteFileStorage {
        let applicationSupport = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
        let directory = applicationSupport
            .appendingPathComponent("PaneNotes", isDirectory: true)
            .appendingPathComponent("Notes", isDirectory: true)
        return NoteFileStorage(directory: directory)
    }

    var directoryExists: Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    func fileURL(for id: Note.ID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).txt", isDirectory: false)
    }

    func createDirectoryIfNeeded() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Reads every note in the folder, creating the folder if it does not exist yet.
    /// Files that are not named like a note are left alone.
    func loadNotes() throws -> [Note] {
        try createDirectoryIfNeeded()
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )

        var notesByID: [Note.ID: Note] = [:]
        for url in urls where url.pathExtension.lowercased() == "txt" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let data = try? Data(contentsOf: url) else { continue }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let modified = values?.contentModificationDate ?? Date()
            let note = Note(id: id, text: String(decoding: data, as: UTF8.self), modified: modified)
            // Two files can name the same note on a case-sensitive disk; keep the newer one.
            if let existing = notesByID[id], existing.modified >= note.modified { continue }
            notesByID[id] = note
        }
        return Array(notesByID.values)
    }

    /// Writes a note's text to its file, replacing the old contents in one step.
    func save(_ note: Note) throws {
        try createDirectoryIfNeeded()
        let url = fileURL(for: note.id)
        try Data(note.text.utf8).write(to: url, options: .atomic)
        // Keep the note's own edit time on the file, so the list sorts the same after a relaunch.
        try? FileManager.default.setAttributes([.modificationDate: note.modified], ofItemAtPath: url.path)
    }

    /// Removes a note's file for good. Does nothing if the note was never saved.
    func remove(id: Note.ID) throws {
        let url = fileURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    /// Deletes a note at the person's request, by way of the Trash when possible.
    func delete(id: Note.ID) throws {
        let url = fileURL(for: id)
        guard movesDeletedNotesToTrash, FileManager.default.fileExists(atPath: url.path) else {
            try remove(id: id)
            return
        }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            // For example, the disk has no Trash. The person asked for a delete, so still remove the file.
            try remove(id: id)
        }
    }
}
