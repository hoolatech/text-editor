import SwiftUI

/// The editor: one pane or two, each with a note of its own under the date it was last edited.
struct NoteEditorView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(EditorTextSize.storageKey) private var textSize = EditorTextSize.standard

    var body: some View {
        let notes = store.paneNotes
        let selected = store.selectedID.flatMap { store.note(id: $0) }

        PaneEditor(
            contents: notes.map { note in
                PaneContent(
                    noteID: note.id,
                    text: note.text,
                    caption: note.modified.formatted(date: .long, time: .shortened)
                )
            },
            split: store.split,
            activePane: store.activePane,
            fontSize: CGFloat(EditorTextSize.clamped(textSize)),
            // A brand-new note is ready to type in straight away.
            focusesOnAppear: selected?.text.isEmpty == true,
            focusRequests: store.editorFocusRequests,
            paneSwitchRequests: store.paneSwitchRequests,
            onTextChange: { id, text in store.updateText(text, for: id) },
            onActivePaneChange: { store.activatePane($0) }
        )
        .background(Color(nsColor: .textBackgroundColor))
    }
}
