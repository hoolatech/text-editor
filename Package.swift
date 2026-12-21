// swift-tools-version: 5.9
import PackageDescription

// Lets the app build and test with just the Swift toolchain (`swift build`, `swift test`),
// so the full Xcode app is not required. Scripts/build-app.sh wraps the result into
// PaneNotes.app. The Xcode project (PaneNotes.xcodeproj) builds the same sources.
let package = Package(
    name: "PaneNotes",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PaneNotes",
            path: "PaneNotes",
            exclude: ["Assets.xcassets", "container-migration.plist"]
        ),
        .testTarget(
            name: "PaneNotesTests",
            dependencies: ["PaneNotes"],
            path: "Tests/PaneNotesTests"
        ),
    ]
)
