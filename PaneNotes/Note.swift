import Foundation

/// A single plain-text note.
struct Note: Identifiable, Hashable {
    let id: UUID
    var text: String
    var modified: Date

    init(id: UUID = UUID(), text: String = "", modified: Date = .now) {
        self.id = id
        self.text = text
        self.modified = modified
    }

    /// Non-empty lines, trimmed of surrounding whitespace.
    private var meaningfulLines: [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The first non-empty line, as in Notes.
    var title: String {
        guard let first = meaningfulLines.first else { return "New Note" }
        return String(first.prefix(100))
    }

    /// The second non-empty line, shown under the title in the list.
    var preview: String {
        let lines = meaningfulLines
        guard lines.count > 1 else { return "No additional text" }
        return String(lines[1].prefix(200))
    }
}
