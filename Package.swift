// swift-tools-version: 5.9
import PackageDescription

// Lets the app build with just the Swift toolchain (`swift build`), so the full
// Xcode app is not required. Scripts/build-app.sh wraps the result into PaneNotes.app.
// The Xcode project (PaneNotes.xcodeproj) builds the same sources.
let package = Package(
    name: "PaneNotes",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PaneNotes",
            path: "PaneNotes",
            exclude: [
                "Assets.xcassets",
                "PaneNotes.entitlements",
            ]
        )
    ]
)
