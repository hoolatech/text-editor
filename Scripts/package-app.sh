#!/bin/bash
#
# Makes a copy of PaneNotes to hand to other people:
#
#     build/PaneNotes-<version>.zip
#
# The zip holds the app, built for both Apple silicon and Intel Macs, and a short
# note on how to open it the first time.
#
# The app is not signed with an Apple Developer ID and not notarized by Apple, so
# macOS asks each person to approve it once. The note walks them through that.
#
# Usage:  Scripts/package-app.sh

set -euo pipefail

cd "$(dirname "$0")/.."

Scripts/build-app.sh release universal

APP="build/PaneNotes.app"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
MIN_MACOS="$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$APP/Contents/Info.plist")"
FOLDER="PaneNotes $VERSION"
STAGE="build/package"
ZIP="build/PaneNotes-$VERSION.zip"

rm -rf "$STAGE" "$ZIP"
mkdir -p "$STAGE/$FOLDER"

# ditto copies the app exactly, signature included.
ditto "$APP" "$STAGE/$FOLDER/PaneNotes.app"

cat > "$STAGE/$FOLDER/How to open PaneNotes.txt" <<NOTE
PaneNotes $VERSION

A simple notes app for the Mac. Your notes stay on your Mac, as plain text files.
It needs macOS ${MIN_MACOS%.0} or later.


HOW TO OPEN IT THE FIRST TIME

PaneNotes does not come from the App Store and is not registered with Apple, so
macOS asks you to approve it once.

1. Drag PaneNotes into your Applications folder.

2. Double-click PaneNotes. macOS says it could not check the app and does not
   open it. Close that message with Done or OK. Do not choose Move to Trash.

3. Open System Settings and click Privacy & Security.

4. Scroll down to Security. Next to the message about PaneNotes, click
   Open Anyway. (On some versions of macOS the button says Open, and
   Open Anyway comes next.) The button is only there for about an hour
   after step 2.

5. Confirm with Open Anyway if asked, then type your Mac password or use Touch ID.

From then on PaneNotes opens like any other app.

Only do this with a copy of PaneNotes that came from someone you trust.


IF OPEN ANYWAY NEVER SHOWS UP

Open the Terminal app, paste this line and press Return:

    xattr -dr com.apple.quarantine /Applications/PaneNotes.app

It removes the mark macOS puts on downloaded apps, for PaneNotes only. Then
open PaneNotes again.


WHERE YOUR NOTES ARE

In PaneNotes, choose File > Show Notes Folder in Finder. Each note is a plain
text file there. Nothing is sent anywhere.
NOTE

# Make sure what goes into the zip is intact and runs on both kinds of Mac.
codesign --verify --deep --strict "$STAGE/$FOLDER/PaneNotes.app"
lipo "$STAGE/$FOLDER/PaneNotes.app/Contents/MacOS/PaneNotes" -verify_arch arm64 x86_64

# --norsrc keeps Finder's extra "._" files out of the zip. Nothing in the app needs them.
ditto -c -k --norsrc --keepParent "$STAGE/$FOLDER" "$ZIP"
rm -rf "$STAGE"

# Unpack the zip the way the person receiving it will, and check the app is still intact.
CHECK="$(mktemp -d)"
ditto -x -k "$ZIP" "$CHECK"
if ! codesign --verify --deep --strict "$CHECK/$FOLDER/PaneNotes.app"; then
    rm -rf "$CHECK"
    echo "The app in $ZIP fails its signature check after unzipping." >&2
    exit 1
fi
rm -rf "$CHECK"

echo "Made $ZIP"
