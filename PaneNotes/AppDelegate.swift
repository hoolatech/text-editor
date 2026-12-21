import AppKit

/// Owns the notes for the life of the app, and makes sure they are saved before it goes away.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = NoteStore(storage: .standard, defaults: UserDefaults.standard)

    func applicationWillResignActive(_ notification: Notification) {
        store.flush()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store.flush()
        guard store.hasUnsavedChanges else { return .terminateNow }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Some changes couldn’t be saved"
        alert.informativeText = "If you quit now, your most recent edits will be lost."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.flush()
    }

    /// Opens the folder that holds the notes' text files.
    func showNotesFolder() {
        store.flush()
        let storage = NoteFileStorage.standard
        try? storage.createDirectoryIfNeeded()
        NSWorkspace.shared.open(storage.directory)
    }
}
