import SwiftUI

@main
struct PaneNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(EditorSplit.storageKey) private var split = EditorSplit.single

    /// A menu checkmark for one way of splitting. Choosing the ticked one goes back to one pane.
    private func isSplit(_ mode: EditorSplit) -> Binding<Bool> {
        Binding(
            get: { split == mode },
            set: { isOn in
                split = isOn ? mode : .single
            }
        )
    }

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

            CommandGroup(before: .sidebar) {
                Toggle("Split Side by Side", isOn: isSplit(.sideBySide))
                    .keyboardShortcut("\\", modifiers: .command)
                Toggle("Split Top and Bottom", isOn: isSplit(.stacked))
                    .keyboardShortcut("\\", modifiers: [.command, .option])
                Divider()
            }
        }
    }
}
