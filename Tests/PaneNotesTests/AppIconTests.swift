import AppKit
import Foundation
import Testing

/// Checks on the icon's files in the repository. The app does not have to be built for them.
@Suite("The app icon's files")
struct AppIconTests {
    /// The folder with the icon's PNG files, found from where this file sits in the repository.
    static let iconSet = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("PaneNotes/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

    /// The part of the icon set's `Contents.json` that these tests read.
    private struct Listing: Decodable {
        struct Slot: Decodable {
            let filename: String?
            let scale: String
            let size: String

            /// The width and height in pixels that the slot stands for: "16x16" at "2x" is 32.
            var pixels: Int? {
                guard let width = size.split(separator: "x").first,
                      let points = Int(width),
                      let factor = Int(scale.dropLast()) else { return nil }
                return points * factor
            }
        }

        let images: [Slot]
    }

    private static func listing() throws -> Listing {
        let file = iconSet.appendingPathComponent("Contents.json", isDirectory: false)
        let data = try Data(contentsOf: file)
        return try JSONDecoder().decode(Listing.self, from: data)
    }

    private static func pngFiles() throws -> [String] {
        let files = try FileManager.default.contentsOfDirectory(atPath: iconSet.path)
        return files.filter { $0.hasSuffix(".png") }
    }

    @Test("Every image the set lists is there at the size of its slot, and no other image is")
    func filesMatchTheList() throws {
        let slots = try Self.listing().images
        let listed = slots.compactMap(\.filename)
        let files = try Self.pngFiles()
        #expect(Set(listed) == Set(files))
        #expect(listed.count == Set(listed).count)

        for slot in slots {
            guard let filename = slot.filename else { continue }
            let pixels = try #require(slot.pixels)
            let file = Self.iconSet.appendingPathComponent(filename, isDirectory: false)
            let data = try Data(contentsOf: file)
            let picture = try #require(NSBitmapImageRep(data: data))
            #expect(picture.pixelsWide == pixels, "\(filename)")
            #expect(picture.pixelsHigh == pixels, "\(filename)")
        }
    }

    /// With 16 and 32 pixel images at 1x in the icon, macOS 26 shows the icon small on a grey
    /// square at those sizes. Without them it reduces a larger image and shows it normally.
    @Test("The set has no 16 or 32 pixel image at 1x, which macOS 26 would put on a grey square")
    func noSmallImagesAt1x() throws {
        let slots = try Self.listing().images
        let small = slots.filter { $0.scale == "1x" && ($0.size == "16x16" || $0.size == "32x32") }
        #expect(small.allSatisfy { $0.filename == nil })

        // Scripts/build-app.sh packs every icon_*.png file, listed or not.
        let files = try Self.pngFiles()
        #expect(!files.contains("icon_16x16.png"))
        #expect(!files.contains("icon_32x32.png"))
    }
}
