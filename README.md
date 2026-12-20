# PaneNotes

A simple, fully local, plain-text notes app for macOS, in the spirit of Notes.

## Status

- [x] Sidebar of notes with new, delete and search
- [ ] Auto-save to local `.txt` files
- [ ] Split one note into two panes
- [ ] Polish and a shareable build

Notes are kept in memory for now, so they do not survive quitting the app yet.

## Build and run

Requires macOS 14 or later.

### Without Xcode

Apple's Command Line Tools are enough (`xcode-select --install` if you don't have them).

```sh
Scripts/build-app.sh
open build/PaneNotes.app
```

The script runs `swift build`, wraps the result into `build/PaneNotes.app` and signs it
for running on this Mac.

### With Xcode

Open `PaneNotes.xcodeproj` in Xcode 16 or later and press ⌘R. Both routes build the same
sources in `PaneNotes/`. The Xcode project has not been built on a Mac with Xcode yet.
