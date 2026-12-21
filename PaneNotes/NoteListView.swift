import SwiftUI

/// The sidebar: every note, most recently edited first.
struct NoteListView: View {
    @Environment(NoteStore.self) private var store

    /// The note selected in the list is the one in the pane the person is working in.
    /// Selecting goes through the store, which shows the note in that pane and tidies up
    /// as the selection moves.
    private var selection: Binding<Note.ID?> {
        Binding(
            get: { store.selectedID },
            set: { store.select($0) }
        )
    }

    var body: some View {
        let notes = store.visibleNotes
        // Reading the selection here makes sure the list follows when the person moves
        // into the other pane, which changes nothing else in the list.
        let _ = store.selectedID

        List(selection: selection) {
            ForEach(notes) { note in
                NoteRow(note: note)
                    .tag(note.id)
                    .contextMenu {
                        Button("Delete", role: .destructive) {
                            store.deleteNote(id: note.id)
                        }
                    }
            }
        }
        .onDeleteCommand {
            store.deleteSelectedNote()
        }
        .overlay {
            if notes.isEmpty {
                if store.searchText.isEmpty {
                    ContentUnavailableView("No Notes", systemImage: "note.text")
                } else {
                    ContentUnavailableView.search(text: store.searchText)
                }
            }
        }
    }
}

private struct NoteRow: View {
    let note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(note.title)
                .font(.headline)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(Self.dateText(for: note.modified))
                Text(note.preview)
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .lineLimit(1)
        }
        .padding(.vertical, 4)
    }

    /// Time for notes edited today, otherwise a short date, as in Notes.
    static func dateText(for date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(date: .numeric, time: .omitted)
    }
}
