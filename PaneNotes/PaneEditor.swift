import SwiftUI

/// The split-capable text editor, for use in SwiftUI.
struct PaneEditor: NSViewRepresentable {
    let text: String
    let split: EditorSplit
    let focusesOnAppear: Bool
    let onTextChange: (String) -> Void

    func makeNSView(context: Context) -> PaneEditorView {
        let editor = PaneEditorView(frame: .zero)
        editor.setText(text)
        editor.setSplit(split)
        editor.onTextChange = onTextChange
        if focusesOnAppear {
            editor.focus()
        }
        return editor
    }

    func updateNSView(_ editor: PaneEditorView, context: Context) {
        editor.onTextChange = onTextChange
        editor.setText(text)
        editor.setSplit(split)
    }
}
