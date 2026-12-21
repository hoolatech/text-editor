import AppKit
import Foundation
@testable import PaneNotes

/// The arrangements most of the tests set up: one pane, or two panes side by side or one
/// above the other. The tests for panes split more than once build their own layouts.
enum TestArrangement: CaseIterable, Sendable {
    case single
    case sideBySide
    case stacked

    /// Which way the two panes are split. Nil for one pane.
    var direction: SplitDirection? {
        switch self {
        case .single:
            return nil
        case .sideBySide:
            return .sideBySide
        case .stacked:
            return .stacked
        }
    }
}

extension PaneEditorViewTests {
    /// The two panes of a `TestArrangement`, and the split between them.
    static let paneIDs = [UUID(), UUID()]
    static let splitID = UUID()

    /// The layout of a `TestArrangement`, with what each pane shows: the first of
    /// `contents` in one pane, or the first two in two panes.
    /// - Parameter ids: The panes to use, first and second. With none, they are `paneIDs`.
    static func arrangement(
        _ contents: [PaneContent],
        split: TestArrangement,
        ids chosenIDs: [Pane.ID]? = nil
    ) -> (layout: PaneLayout, contents: [Pane.ID: PaneContent]) {
        let ids = chosenIDs ?? paneIDs
        let first = Pane(id: ids[0], noteID: contents[0].noteID)
        guard contents.count > 1, let direction = split.direction else {
            return (.pane(first), [first.id: contents[0]])
        }
        let second = Pane(id: ids[1], noteID: contents[1].noteID)
        let layout = PaneLayout.split(
            PaneSplit(id: splitID, direction: direction, first: .pane(first), second: .pane(second))
        )
        return (layout, [first.id: contents[0], second.id: contents[1]])
    }
}

extension PaneEditorView {
    /// Shows one note in one pane, or two notes in two panes, the way a `TestArrangement`
    /// says. Two panes need two notes.
    ///
    /// Going back to one pane, the pane that stays is the one that already shows the note
    /// that is staying. If both do, or neither does, it is the pane being worked in.
    /// - Parameter activePane: The position of the pane being worked in.
    func show(_ contents: [PaneContent], split: TestArrangement, activePane: Int = 0) {
        guard !contents.isEmpty else { return }
        let ids = PaneEditorViewTests.paneIDs
        let current = paneLayout.panes.map(\.id).filter { ids.contains($0) }

        if contents.count == 1 || split == .single {
            let noteID = contents[0].noteID
            let showing = current.filter { paneView(for: $0)?.document.noteID == noteID }
            var kept = showing.first ?? ids[0]
            if showing.contains(activePaneID) || (showing.isEmpty && current.contains(activePaneID)) {
                kept = activePaneID
            }
            let one = PaneEditorViewTests.arrangement([contents[0]], split: .single, ids: [kept, kept])
            show(one.layout, contents: one.contents, activePane: kept)
            return
        }

        // A pane that is alone becomes the first of the two.
        var order = ids
        if current.count == 2 {
            order = current
        } else if current == [ids[1]] {
            order = [ids[1], ids[0]]
        }
        let two = PaneEditorViewTests.arrangement(contents, split: split, ids: order)
        show(two.layout, contents: two.contents, activePane: order[min(max(activePane, 0), 1)])
    }

    /// The arrangement the editor shows, for an editor with one pane or two.
    var split: TestArrangement {
        guard case .split(let split) = paneLayout else { return .single }
        return split.direction == .sideBySide ? .sideBySide : .stacked
    }

    /// The view of the outermost split. Only for an editor that shows more than one pane.
    var splitView: PaneSplitView {
        guard case .split(let split) = paneLayout, let view = splitView(for: split.id) else {
            fatalError("An editor with one pane has no split")
        }
        return view
    }

    /// A pane's position in reading order, or -1 for a pane that is not in the editor.
    func position(of id: Pane.ID) -> Int {
        paneLayout.panes.firstIndex { $0.id == id } ?? -1
    }

    /// The position, in reading order, of the pane being worked in.
    var activePane: Int {
        position(of: activePaneID)
    }
}

extension NoteStore {
    /// The position, in reading order, of the pane being worked in.
    var activePane: Int {
        panes.firstIndex { $0.id == activePaneID } ?? -1
    }

    /// Moves into the pane at a position in reading order. A position with no pane is ignored.
    func activatePane(_ position: Int) {
        let all = panes
        guard all.indices.contains(position) else { return }
        activatePane(all[position].id)
    }

    /// The arrangement of panes in one line. Each pane is the text of its note, `empty` for
    /// a note with nothing in it, or `none` for no note. Panes side by side have `|` between
    /// them, and panes one above the other have `/`.
    var outline: String {
        outline(of: paneLayout)
    }

    private func outline(of part: PaneLayout) -> String {
        switch part {
        case .pane(let pane):
            guard let shown = pane.noteID.flatMap({ note(id: $0) }) else { return "none" }
            return shown.text.isEmpty ? "empty" : shown.text
        case .split(let split):
            let between = split.direction == .sideBySide ? " | " : " / "
            return "(" + outline(of: split.first) + between + outline(of: split.second) + ")"
        }
    }
}
