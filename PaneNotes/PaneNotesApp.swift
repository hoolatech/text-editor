import SwiftUI

@main
struct PaneNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// The arrangement of panes, as the store last saved it. The menus read it from here,
    /// and change it through the store, which gives a new pane its note.
    @AppStorage(EditorSplit.storageKey) private var split = EditorSplit.single
    @AppStorage(EditorTextSize.storageKey) private var textSize = EditorTextSize.standard

    /// A menu checkmark for one way of splitting. Choosing the ticked one goes back to one pane.
    private func isSplit(_ mode: EditorSplit) -> Binding<Bool> {
        Binding(
            get: { split == mode },
            set: { isOn in
                appDelegate.store.setSplit(isOn ? mode : .single)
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

            // Find, spelling and the other standard text commands, in the Edit menu.
            TextEditingCommands()

            CommandGroup(after: .textEditing) {
                // Moving the insertion point into the search field needs macOS 15.
                if #available(macOS 15.0, *) {
                    Button("Search All Notes") {
                        appDelegate.store.focusSearch()
                    }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                }
            }

            // Show and hide the sidebar, in the View menu.
            SidebarCommands()

            CommandGroup(before: .sidebar) {
                Toggle("Split Side by Side", isOn: isSplit(.sideBySide))
                    .keyboardShortcut("\\", modifiers: .command)
                Toggle("Split Top and Bottom", isOn: isSplit(.stacked))
                    .keyboardShortcut("\\", modifiers: [.command, .option])
                Button("Switch to Other Pane") {
                    appDelegate.store.switchPane()
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(split == .single)

                Divider()

                Button("Make Text Bigger") {
                    textSize = EditorTextSize.bigger(than: textSize)
                }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(textSize >= EditorTextSize.largest)

                Button("Make Text Smaller") {
                    textSize = EditorTextSize.smaller(than: textSize)
                }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(textSize <= EditorTextSize.smallest)

                Button("Default Text Size") {
                    textSize = EditorTextSize.standard
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(textSize == EditorTextSize.standard)

                Divider()
            }
        }
    }
}
