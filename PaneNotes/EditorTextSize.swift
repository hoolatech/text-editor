import Foundation

/// The size of the text in the editor, which the person changes from the View menu.
enum EditorTextSize {
    /// The key this choice is remembered under between launches.
    static let storageKey = "editorTextSize"

    /// The size a new copy of the app starts with, in points.
    static let standard: Double = 14

    /// The sizes the menu steps through, in points.
    static let sizes: [Double] = [10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24, 28, 32, 36]

    static var smallest: Double { sizes[0] }
    static var largest: Double { sizes[sizes.count - 1] }

    /// The next size up, or the largest size if there is none.
    static func bigger(than size: Double) -> Double {
        sizes.first(where: { $0 > size }) ?? largest
    }

    /// The next size down, or the smallest size if there is none.
    static func smaller(than size: Double) -> Double {
        sizes.last(where: { $0 < size }) ?? smallest
    }

    /// A size the editor can use, whatever was stored.
    static func clamped(_ size: Double) -> Double {
        guard size.isFinite else { return standard }
        return min(max(size, smallest), largest)
    }
}
