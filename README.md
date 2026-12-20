# PaneNotes

A simple, fully local, plain-text notes app for macOS, in the spirit of Notes.

## Status

- [x] Sidebar of notes with new, delete and search
- [x] Auto-save to local `.txt` files
- [ ] Split one note into two panes
- [ ] Polish and a shareable build

## Where notes live

Each note is a plain UTF-8 text file in

```
~/Library/Application Support/PaneNotes/Notes
```

named after the note's internal ID, for example `3F2504E0-4F89-11D3-9A0C-0305E82C3301.txt`.
**File > Show Notes Folder in Finder** opens that folder. Nothing leaves your Mac.

- Notes are saved within about half a second of an edit, and again whenever you switch
  apps or quit.
- A note you delete is moved to the Trash, so it can be put back from Finder.
- A note with nothing in it is not kept.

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

## Tests

```sh
swift test
```

The tests cover saving, loading and deleting notes against real files in a temporary
folder, plus the behaviour of the notes list.

## Signing and the App Sandbox

Builds are signed "ad hoc", for running on the Mac that built them, with the hardened
runtime on and the App Sandbox off. With an ad-hoc signature macOS treats every new build
of a sandboxed app as a different app and asks before letting it back into its own
container, so the sandbox is best turned on together with a real signing identity.
