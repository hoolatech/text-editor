# PaneNotes

A simple, fully local, plain-text notes app for macOS, in the spirit of Notes.

## Status

- [x] Sidebar of notes with new, delete and search
- [x] Auto-save to local `.txt` files
- [x] Panes that can be split again and again, each with a note of its own
- [x] Text size, more keyboard shortcuts, an app icon and a build to share

## Panes

The editor starts as one pane. **Split Right** and **Split Down** in the toolbar split the
pane you are working in. That pane keeps its note, and a new pane opens on its right or
underneath it, on a new, empty note that is ready to type in. Any pane can be split again,
either way, so you can have one tall pane on the left and three on the right, or whatever
suits the notes you have open. The panes you are not splitting stay exactly as they are.

Each pane shows a note of its own. The sidebar goes with the pane you are working in, which
is the one you last clicked or typed in: its note is the one selected in the list, and
clicking another note in the list shows that note in this pane. The other panes do not
change. ⌘N starts a new note in the pane you are working in. The date above that pane is
a little darker than the dates above the others.

To see two parts of one long note at once, pick the same note for two panes. They then
share its text: typing in one appears in the other straight away, and each pane scrolls on
its own.

**Close Pane** in the toolbar closes the pane you are working in, and the pane or panes
next to it take over its space. Its note stays in the list, unless there is nothing in it.
**View > Close Other Panes** goes back to a single pane, the one you are working in.

Drag a divider to resize the panes on either side of it. A pane is only split while both
halves would be at least 160 points wide, or 100 points high. For a smaller pane the Mac
plays its alert sound instead. The panes and their notes are remembered for the next time
the app opens. The dividers go back to the middle.

The same commands are in the **View** menu, together with **Next Pane** and
**Previous Pane**, which move the insertion point from pane to pane.

## Keyboard shortcuts

| Shortcut | What it does |
| --- | --- |
| ⌘N | New note, in the pane you are working in |
| ⌘\ | Split the pane you are working in, with a new pane on its right |
| ⌥⌘\ | Split the pane you are working in, with a new pane underneath |
| ⇧⌘W | Close the pane you are working in |
| ⌥⇧⌘W | Close the other panes |
| ⌥⌘→ and ⌥⌘← | Move the insertion point to the next or the previous pane |
| ⌘+ and ⌘- | Make the text bigger or smaller |
| ⌘0 | Back to the default text size |
| ⌘F | Find in the note. ⌘G and ⇧⌘G go to the next and previous match |
| ⇧⌘F | Search all notes (macOS 15 or later) |
| ⌃⌘S | Show or hide the sidebar |
| Delete | With a note selected in the sidebar, delete it |

The text size applies to every note and is remembered. Light and dark mode follow the
system setting.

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
- A note with nothing in it is not kept. It leaves the list once no pane shows it.

## Build and run

Requires macOS 14 or later.

### Without Xcode

Apple's Command Line Tools are enough (`xcode-select --install` if you don't have them).

```sh
Scripts/build-app.sh
open build/PaneNotes.app
```

The script runs `swift build`, wraps the result into `build/PaneNotes.app`, adds the icon
and signs the app for running on this Mac. To keep the app, drag it from `build` into your
Applications folder.

### With Xcode

Open `PaneNotes.xcodeproj` in Xcode 16 or later and press ⌘R. Both routes build the same
sources in `PaneNotes/`. The Xcode project has not been built on a Mac with Xcode yet.

## Sharing the app

```sh
Scripts/package-app.sh
```

makes `build/PaneNotes-<version>.zip`. Inside is the app, built for both Apple silicon and
Intel Macs, and **How to open PaneNotes.txt** for the person you send it to.

The app is not signed with an Apple Developer ID and not notarized by Apple, so macOS does
not open it on a double-click the first time. Each person approves it once, under
**System Settings > Privacy & Security > Open Anyway**. The note in the zip has the steps.
(Up to macOS 14, Control-clicking the app and choosing Open also worked. macOS 15
[removed that shortcut](https://developer.apple.com/news/?id=saqachfa).)

For an app that opens with a plain double-click on any Mac, it has to be signed with a
Developer ID certificate and notarized, which needs a paid Apple Developer Program
membership. `Scripts/build-app.sh` is the place to change the `codesign` identity.

## Tests

```sh
Scripts/test.sh
```

With Xcode installed this is the same as `swift test`. With only the Command Line Tools,
plain `swift test` cannot find the Testing framework, and the script points it there.

The tests cover saving, loading and deleting notes against real files in a temporary
folder, the behaviour of the notes list, how panes are split and closed, which note each
pane shows and how all of that is remembered between launches, and the editor's panes (a
note in each, the same note in several, panes split several times over, scrolling, undo,
text size, moving between panes, dragging the dividers, and where a pane is scrolled to
after it is opened or resized), laid out in a window that is never shown. Two more check
that the icon's image files match the list in their folder. No test reads or writes your
own notes or the app's preferences.

To also write pictures of the editor, the window and the app icon for a visual check:

```sh
PANENOTES_SNAPSHOT_DIR=build/snapshots Scripts/test.sh
```

## The app icon

The drawings are in `Design/AppIcon/`: a detailed one for 128 pixels and up, and simpler
ones for 64 and 32 pixels. The PNG files in `PaneNotes/Assets.xcassets/AppIcon.appiconset`
were rendered from them. `Scripts/build-app.sh` packs those PNG files into the app's icon,
and the Xcode project uses them directly.

The set has no 16 or 32 pixel image at 1x, and that is on purpose. With those two in the
set, macOS 26 shows the icon small on a grey square at those sizes. Without them, macOS 26
makes those two sizes itself from the larger images. They come out a little soft, and only
screens that are not Retina show them. A Retina screen shows the 32 and 64 pixel drawings
at those sizes, and both are sharp. (Checked on macOS 26.5.1. Redrawing the 64 pixel
image does not change the two sizes macOS makes itself.)

## Signing and the App Sandbox

Builds from `Scripts/build-app.sh`, and Debug builds in Xcode, are signed "ad hoc", without
an Apple Developer ID, with the hardened runtime on and the App Sandbox off. With an ad-hoc
signature macOS treats every new build of a sandboxed app as a different app and asks before
letting it back into its own container.

Release builds in Xcode are for the Mac App Store. They need an Apple Developer account and
have the App Sandbox on. A sandboxed copy keeps its notes in
`~/Library/Containers/com.hoolatech.PaneNotes/Data/Library/Application Support/PaneNotes/Notes`.
The first time it runs, macOS moves the notes of an earlier, unsandboxed copy there, as
`PaneNotes/container-migration.plist` tells it to. macOS does this only while it creates the
container, so not on a Mac that already has a container for PaneNotes.

## Mac App Store

```sh
TEAM_ID=XXXXXXXXXX Scripts/app-store.sh          # signed package in build/app-store
TEAM_ID=XXXXXXXXXX Scripts/app-store.sh upload   # sends the build to App Store Connect
```

The script needs Xcode signed in to an account in the Apple Developer Program. It has not
been run yet. The text for the store page is in `AppStore/listing.md`, and the privacy policy
is `PRIVACY.md`.
