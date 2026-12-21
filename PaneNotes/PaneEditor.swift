import SwiftUI

/// The editor's panes, for use in SwiftUI.
struct PaneEditor: NSViewRepresentable {
    /// What each pane shows: one entry for one pane, two for a split.
    let contents: [PaneContent]
    let split: EditorSplit
    /// The pane the person is working in.
    let activePane: Int
    let fontSize: CGFloat
    let focusesOnAppear: Bool
    /// A change in this number puts the insertion point in the pane the person is working in.
    let focusRequests: Int
    /// A change in this number moves the insertion point to the other pane.
    let paneSwitchRequests: Int
    /// Called with a note and its new text after the person edits it.
    let onTextChange: (Note.ID, String) -> Void
    /// Called with a pane's position when the person moves into it.
    let onActivePaneChange: (Int) -> Void

    /// Remembers the requests already carried out.
    final class Coordinator {
        var focusRequests = 0
        var paneSwitchRequests = 0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PaneEditorView {
        let editor = PaneEditorView(frame: .zero)
        editor.setFontSize(fontSize)
        editor.show(contents, split: split, activePane: activePane)
        editor.onTextChange = onTextChange
        editor.onActivePaneChange = onActivePaneChange
        context.coordinator.focusRequests = focusRequests
        context.coordinator.paneSwitchRequests = paneSwitchRequests
        if focusesOnAppear {
            editor.focus()
        }
        return editor
    }

    func updateNSView(_ editor: PaneEditorView, context: Context) {
        editor.onTextChange = onTextChange
        editor.onActivePaneChange = onActivePaneChange
        editor.setFontSize(fontSize)
        editor.show(contents, split: split, activePane: activePane)

        let coordinator = context.coordinator
        if coordinator.focusRequests != focusRequests {
            coordinator.focusRequests = focusRequests
            editor.focus()
        }
        if coordinator.paneSwitchRequests != paneSwitchRequests {
            coordinator.paneSwitchRequests = paneSwitchRequests
            // Moving into the other pane changes which note is selected in the sidebar,
            // so let this update finish first.
            Task { @MainActor in
                editor.switchPane()
            }
        }
    }
}
