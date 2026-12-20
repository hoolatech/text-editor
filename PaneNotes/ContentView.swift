import SwiftUI

struct ContentView: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        @Bindable var store = store

        NavigationSplitView {
            NoteListView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 400)
        } detail: {
            if let id = store.selectedID, store.note(id: id) != nil {
                NoteEditorView(noteID: id)
                    .id(id)
            } else {
                ContentUnavailableView(
                    "No Note Selected",
                    systemImage: "note.text",
                    description: Text("Select a note, or press ⌘N to create one.")
                )
            }
        }
        .searchable(text: $store.searchText, placement: .sidebar, prompt: "Search")
        .toolbar {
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
    }
}

#Preview {
    ContentView()
        .environment(NoteStore())
}
