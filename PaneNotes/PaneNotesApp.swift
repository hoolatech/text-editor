import AppKit
import SwiftUI

@main
struct PaneNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// The number of panes, as the store last saved it. The menus read it from here, to
    /// know whether there is a pane to close or to move to.
    @AppStorage(NoteStore.paneCountKey) private var paneCount = 1
    @AppStorage(EditorTextSize.storageKey) private var textSize = EditorTextSize.standard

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
                // The panes.
                Group {
                    Button("Split Right") {
                        appDelegate.store.splitActivePaneOrBeep(.sideBySide)
                    }
                    .keyboardShortcut("\\", modifiers: .command)

                    Button("Split Down") {
                        appDelegate.store.splitActivePaneOrBeep(.stacked)
                    }
                    .keyboardShortcut("\\", modifiers: [.command, .option])

                    Button("Close Pane") {
                        appDelegate.store.closeActivePane()
                    }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
                    .disabled(paneCount < 2)

                    Button("Close Other Panes") {
                        appDelegate.store.closeOtherPanes()
                    }
                    .keyboardShortcut("w", modifiers: [.command, .option, .shift])
                    .disabled(paneCount < 2)

                    Divider()

                    Button("Next Pane") {
                        appDelegate.store.activateNextPane()
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(paneCount < 2)

                    Button("Previous Pane") {
                        appDelegate.store.activatePreviousPane()
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .disabled(paneCount < 2)

                    Divider()
                }

                // The size of the text.
                Group {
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
}

extension NoteStore {
    /// Splits the pane the person is working in, for the menus and the toolbar. When that
    /// pane is too small to split, the Mac's alert sound says so.
    func splitActivePaneOrBeep(_ direction: SplitDirection) {
        if !splitActivePane(direction) {
            NSSound.beep()
        }
    }
}
