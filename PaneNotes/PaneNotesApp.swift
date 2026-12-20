import SwiftUI

@main
struct PaneNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("PaneNotes", id: "main") {
            ContentView()
                .environment(appDelegate.store)
                .frame(minWidth: 620, minHeight: 400)
        }
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") {
                    appDelegate.store.createNote()
                }
                .keyboardShortcut("n")

                Divider()

                Button("Show Notes Folder in Finder") {
                    appDelegate.showNotesFolder()
                }
            }
        }
    }
}
