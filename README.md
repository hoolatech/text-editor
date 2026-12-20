# PaneNotes

A simple, fully local, plain-text notes app for macOS, in the spirit of Notes.

## Status

- [x] Sidebar of notes with new, delete and search
- [ ] Auto-save to local `.txt` files
- [ ] Split one note into two panes
- [ ] Polish and a shareable build

Notes are kept in memory for now, so they do not survive quitting the app yet.

## Build and run

Requires Xcode 16 or later and macOS 14 or later.

1. Open `PaneNotes.xcodeproj` in Xcode.
2. Press ⌘R.

Or from Terminal:

```sh
xcodebuild -project PaneNotes.xcodeproj -scheme PaneNotes -configuration Debug build
```
