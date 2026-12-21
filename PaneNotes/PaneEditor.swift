import SwiftUI

/// The editor's panes, for use in SwiftUI.
struct PaneEditor: NSViewRepresentable {
    /// How the panes are arranged.
    let layout: PaneLayout
    /// What each pane shows.
    let contents: [Pane.ID: PaneContent]
    /// The pane the person is working in.
    let activePane: Pane.ID
    let fontSize: CGFloat
    let focusesOnAppear: Bool
    /// A change in this number puts the insertion point in the pane the person is working in.
    let focusRequests: Int
    /// Called with a note and its new text after the person edits it.
    let onTextChange: (Note.ID, String) -> Void
    /// Called with a pane when the person moves into it.
    let onActivePaneChange: (Pane.ID) -> Void
    /// Called once, with a way to ask whether a pane has room to be split in two.
    var onRoomCheckReady: ((@escaping (Pane.ID, SplitDirection) -> Bool) -> Void)?

    /// Remembers the requests already carried out.
    final class Coordinator {
        var focusRequests = 0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PaneEditorView {
        let editor = PaneEditorView(frame: .zero)
        editor.setFontSize(fontSize)
        editor.show(layout, contents: contents, activePane: activePane)
        editor.onTextChange = onTextChange
        editor.onActivePaneChange = onActivePaneChange
        // Once the editor has gone, nothing is too small to split.
        onRoomCheckReady?({ [weak editor] pane, direction in
            editor?.hasRoom(toSplit: pane, direction) ?? true
        })
        context.coordinator.focusRequests = focusRequests
        if focusesOnAppear {
            editor.focus()
        }
        return editor
    }

    func updateNSView(_ editor: PaneEditorView, context: Context) {
        editor.onTextChange = onTextChange
        editor.onActivePaneChange = onActivePaneChange
        editor.setFontSize(fontSize)
        editor.show(layout, contents: contents, activePane: activePane)

        let coordinator = context.coordinator
        if coordinator.focusRequests != focusRequests {
            coordinator.focusRequests = focusRequests
            editor.focus()
        }
    }
}
