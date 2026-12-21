import Foundation

/// One pane of the editor, and the note it shows.
struct Pane: Identifiable, Equatable {
    let id: UUID

    /// The note the pane shows. Only a pane that is alone in the editor can show none.
    var noteID: Note.ID?

    init(id: UUID = UUID(), noteID: Note.ID? = nil) {
        self.id = id
        self.noteID = noteID
    }
}

/// Which way a pane is split in two.
enum SplitDirection: String, CaseIterable, Sendable {
    /// The two halves sit next to each other, and the new pane is the one on the right.
    case sideBySide
    /// One half sits above the other, and the new pane is the one underneath.
    case stacked
}

/// A split: two halves, each of them a pane or a split of its own.
struct PaneSplit: Identifiable, Equatable {
    let id: UUID
    var direction: SplitDirection
    var first: PaneLayout
    var second: PaneLayout

    init(id: UUID = UUID(), direction: SplitDirection, first: PaneLayout, second: PaneLayout) {
        self.id = id
        self.direction = direction
        self.first = first
        self.second = second
    }
}

/// How the editor's panes are arranged: one pane, or a split whose halves can be split again,
/// as often as there is room for.
indirect enum PaneLayout: Equatable {
    case pane(Pane)
    case split(PaneSplit)

    /// The panes in reading order: left before right, and top before bottom.
    var panes: [Pane] {
        switch self {
        case .pane(let pane):
            return [pane]
        case .split(let split):
            return split.first.panes + split.second.panes
        }
    }

    /// The splits, each one before the splits inside it.
    var splits: [PaneSplit] {
        switch self {
        case .pane:
            return []
        case .split(let split):
            return [split] + split.first.splits + split.second.splits
        }
    }

    func pane(id: Pane.ID) -> Pane? {
        panes.first { $0.id == id }
    }

    /// True when both layouts have the same panes and splits in the same places, whatever
    /// notes the panes show.
    func hasSameShape(as other: PaneLayout) -> Bool {
        switch (self, other) {
        case (.pane(let mine), .pane(let theirs)):
            return mine.id == theirs.id
        case (.split(let mine), .split(let theirs)):
            return mine.id == theirs.id && mine.direction == theirs.direction
                && mine.first.hasSameShape(as: theirs.first)
                && mine.second.hasSameShape(as: theirs.second)
        default:
            return false
        }
    }

    // MARK: Changing

    /// This layout with another note, or none, in one of its panes.
    func showing(_ noteID: Note.ID?, inPane id: Pane.ID) -> PaneLayout {
        switch self {
        case .pane(var pane):
            guard pane.id == id else { return self }
            pane.noteID = noteID
            return .pane(pane)
        case .split(var split):
            split.first = split.first.showing(noteID, inPane: id)
            split.second = split.second.showing(noteID, inPane: id)
            return .split(split)
        }
    }

    /// This layout with one of its panes split in two. The pane itself becomes the first
    /// half, and `newPane` the second.
    func splitting(_ id: Pane.ID, _ direction: SplitDirection, adding newPane: Pane) -> PaneLayout {
        switch self {
        case .pane(let pane):
            guard pane.id == id else { return self }
            return .split(PaneSplit(direction: direction, first: self, second: .pane(newPane)))
        case .split(var split):
            split.first = split.first.splitting(id, direction, adding: newPane)
            split.second = split.second.splitting(id, direction, adding: newPane)
            return .split(split)
        }
    }

    /// This layout without one of its panes. The other half of that pane's split takes over
    /// the space. `neighbour` is the pane next to where the removed one was, in reading order.
    ///
    /// Nil when the pane is not part of this layout, or is the only pane in it.
    func removing(_ id: Pane.ID) -> (layout: PaneLayout, neighbour: Pane.ID)? {
        guard case .split(var split) = self else { return nil }

        if case .pane(let pane) = split.first, pane.id == id {
            guard let next = split.second.panes.first else { return nil }
            return (split.second, next.id)
        }
        if case .pane(let pane) = split.second, pane.id == id {
            guard let previous = split.first.panes.last else { return nil }
            return (split.first, previous.id)
        }
        if let (remaining, neighbour) = split.first.removing(id) {
            split.first = remaining
            return (.split(split), neighbour)
        }
        if let (remaining, neighbour) = split.second.removing(id) {
            split.second = remaining
            return (.split(split), neighbour)
        }
        return nil
    }
}

// MARK: Remembering a layout

extension PaneLayout {
    /// A layout with more panes than this is not taken back from the preferences. No
    /// window has room for that many, so the text must have come from somewhere else.
    static let mostPanesRemembered = 64

    /// One part of a layout, as it is written down: a pane with its note, or a split with
    /// its two halves.
    private struct SavedPart: Codable {
        /// A pane: the note it shows, or nothing between the quotes for no note.
        var note: String?
        /// A split: which way it goes.
        var direction: String?
        /// A split: its two halves.
        var halves: [SavedPart]?
    }

    private var savedPart: SavedPart {
        switch self {
        case .pane(let pane):
            return SavedPart(note: pane.noteID?.uuidString ?? "")
        case .split(let split):
            return SavedPart(
                direction: split.direction.rawValue,
                halves: [split.first.savedPart, split.second.savedPart]
            )
        }
    }

    /// The layout as a line of text, to keep in the preferences between launches.
    var saved: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(savedPart) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The layout that a line of text from `saved` stands for, with new panes and splits.
    /// Nil for text that makes no sense.
    init?(saved: String) {
        guard let part = try? JSONDecoder().decode(SavedPart.self, from: Data(saved.utf8)),
              let layout = PaneLayout(part),
              layout.panes.count <= Self.mostPanesRemembered else { return nil }
        self = layout
    }

    private init?(_ part: SavedPart) {
        if let halves = part.halves {
            guard halves.count == 2,
                  let direction = SplitDirection(rawValue: part.direction ?? ""),
                  let first = PaneLayout(halves[0]),
                  let second = PaneLayout(halves[1]) else { return nil }
            self = .split(PaneSplit(direction: direction, first: first, second: second))
        } else if let note = part.note {
            self = .pane(Pane(noteID: UUID(uuidString: note)))
        } else {
            return nil
        }
    }
}
