import Foundation

/// How the editor is arranged. Each pane shows a note of its own.
enum EditorSplit: String, CaseIterable {
    /// One pane.
    case single
    /// Two panes next to each other.
    case sideBySide
    /// Two panes, one above the other.
    case stacked

    /// The key this choice is remembered under between launches.
    static let storageKey = "editorSplit"
}
