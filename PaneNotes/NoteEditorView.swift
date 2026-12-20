import SwiftUI

/// The editor for one note: its edit date, then the text in one or two panes.
struct NoteEditorView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(EditorSplit.storageKey) private var split = EditorSplit.single
    let noteID: Note.ID

    var body: some View {
        let note = store.note(id: noteID)

        VStack(spacing: 0) {
            if let note {
                Text(note.modified.formatted(date: .long, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }

            PaneEditor(
                text: note?.text ?? "",
                split: split,
                // A brand-new note is ready to type in straight away.
                focusesOnAppear: note?.text.isEmpty == true,
                onTextChange: { store.updateText($0, for: noteID) }
            )
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}
