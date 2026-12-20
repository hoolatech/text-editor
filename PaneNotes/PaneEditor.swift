import SwiftUI

/// The split-capable text editor, for use in SwiftUI.
struct PaneEditor: NSViewRepresentable {
    let text: String
    let split: EditorSplit
    let fontSize: CGFloat
    let focusesOnAppear: Bool
    /// A change in this number puts the insertion point in the editor.
    let focusRequests: Int
    /// A change in this number moves the insertion point to the other pane.
    let paneSwitchRequests: Int
    let onTextChange: (String) -> Void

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
        editor.setText(text)
        editor.setSplit(split)
        editor.onTextChange = onTextChange
        context.coordinator.focusRequests = focusRequests
        context.coordinator.paneSwitchRequests = paneSwitchRequests
        if focusesOnAppear {
            editor.focus()
        }
        return editor
    }

    func updateNSView(_ editor: PaneEditorView, context: Context) {
        editor.onTextChange = onTextChange
        editor.setFontSize(fontSize)
        editor.setText(text)
        editor.setSplit(split)

        let coordinator = context.coordinator
        if coordinator.focusRequests != focusRequests {
            coordinator.focusRequests = focusRequests
            editor.focus()
        }
        if coordinator.paneSwitchRequests != paneSwitchRequests {
            coordinator.paneSwitchRequests = paneSwitchRequests
            editor.switchPane()
        }
    }
}
