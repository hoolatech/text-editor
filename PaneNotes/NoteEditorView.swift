import SwiftUI

/// The editor: one pane or several, each with a note of its own under the date it was last
/// edited.
struct NoteEditorView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(EditorTextSize.storageKey) private var textSize = EditorTextSize.standard

    /// What each pane shows: its note's text, under the date the note was last edited.
    private var contents: [Pane.ID: PaneContent] {
        var contents: [Pane.ID: PaneContent] = [:]
        for pane in store.panes {
            guard let note = pane.noteID.flatMap({ store.note(id: $0) }) else { continue }
            contents[pane.id] = PaneContent(
                noteID: note.id,
                text: note.text,
                caption: note.modified.formatted(date: .long, time: .shortened)
            )
        }
        return contents
    }

    var body: some View {
        let selected = store.selectedID.flatMap { store.note(id: $0) }

        PaneEditor(
            layout: store.paneLayout,
            contents: contents,
            activePane: store.activePaneID,
            fontSize: CGFloat(EditorTextSize.clamped(textSize)),
            // A brand-new note is ready to type in straight away.
            focusesOnAppear: selected?.text.isEmpty == true,
            focusRequests: store.editorFocusRequests,
            onTextChange: { id, text in store.updateText(text, for: id) },
            onActivePaneChange: { store.activatePane($0) },
            onRoomCheckReady: { store.roomToSplit = $0 }
        )
        .background(Color(nsColor: .textBackgroundColor))
    }
}
