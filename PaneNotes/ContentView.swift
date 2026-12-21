import SwiftUI

struct ContentView: View {
    @Environment(NoteStore.self) private var store

    private var isShowingStorageProblem: Binding<Bool> {
        Binding(
            get: { store.storageProblem != nil },
            set: { isShowing in
                if !isShowing {
                    store.storageProblem = nil
                }
            }
        )
    }

    var body: some View {
        @Bindable var bindableStore = store
        // Reading the arrangement here makes sure the toolbar follows a change made from
        // the View menu.
        let _ = store.paneLayout

        NavigationSplitView {
            NoteListView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 400)
        } detail: {
            if let id = store.selectedID, store.note(id: id) != nil {
                NoteEditorView()
            } else {
                ContentUnavailableView(
                    "No Note Selected",
                    systemImage: "note.text",
                    description: Text("Select a note, or press ⌘N to create one.")
                )
            }
        }
        .searchable(text: $bindableStore.searchText, placement: .sidebar, prompt: "Search")
        .modifier(SearchFieldFocus(requests: store.searchFocusRequests))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.splitActivePaneOrBeep(.sideBySide)
                } label: {
                    Label("Split Right", systemImage: "rectangle.split.2x1")
                }
                .help("Split the pane you are working in, with a new pane on its right (⌘\\)")

                Button {
                    store.splitActivePaneOrBeep(.stacked)
                } label: {
                    Label("Split Down", systemImage: "rectangle.split.1x2")
                }
                .help("Split the pane you are working in, with a new pane underneath (⌥⌘\\)")

                Button {
                    store.closeActivePane()
                } label: {
                    Label("Close Pane", systemImage: "xmark.rectangle")
                }
                .help("Close the pane you are working in (⇧⌘W)")
                .disabled(!store.hasSeveralPanes)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.deleteSelectedNote()
                } label: {
                    Label("Delete Note", systemImage: "trash")
                }
                .help("Delete the selected note")
                .disabled(store.selectedID == nil)

                Button {
                    store.createNote()
                } label: {
                    Label("New Note", systemImage: "square.and.pencil")
                }
                .help("Create a note (⌘N)")
            }
        }
        .alert(
            store.storageProblem?.title ?? "",
            isPresented: isShowingStorageProblem,
            presenting: store.storageProblem
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.details)
        }
    }
}

/// Puts the insertion point in the search field each time `requests` changes.
/// SwiftUI can only do this from macOS 15 on; on macOS 14 nothing happens.
private struct SearchFieldFocus: ViewModifier {
    let requests: Int
    @FocusState private var isSearchFocused: Bool

    init(requests: Int) {
        self.requests = requests
    }

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .searchFocused($isSearchFocused)
                .onChange(of: requests) {
                    isSearchFocused = true
                }
        } else {
            content
        }
    }
}
