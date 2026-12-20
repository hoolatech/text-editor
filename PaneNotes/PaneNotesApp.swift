import SwiftUI

@main
struct PaneNotesApp: App {
    @State private var store = NoteStore()

    var body: some Scene {
        Window("PaneNotes", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 620, minHeight: 400)
        }
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") {
                    store.createNote()
                }
                .keyboardShortcut("n")
            }
        }
    }
}
