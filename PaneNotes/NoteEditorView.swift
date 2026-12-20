import SwiftUI

/// The plain-text editor for one note.
struct NoteEditorView: View {
    @Environment(NoteStore.self) private var store
    let noteID: Note.ID

    @FocusState private var isFocused: Bool

    private var text: Binding<String> {
        Binding(
            get: { store.note(id: noteID)?.text ?? "" },
            set: { store.updateText($0, for: noteID) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if let note = store.note(id: noteID) {
                Text(note.modified.formatted(date: .long, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }

            TextEditor(text: text)
                .font(.system(size: 14))
                .scrollContentBackground(.hidden)
                .focused($isFocused)
                .padding(.horizontal, 12)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            // A brand-new note is ready to type in straight away.
            if store.note(id: noteID)?.text.isEmpty == true {
                isFocused = true
            }
        }
    }
}
