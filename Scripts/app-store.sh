#!/bin/bash
#
# Builds PaneNotes for the Mac App Store. Needs the full Xcode app, signed in to an
# account in the Apple Developer Program (Xcode > Settings > Accounts).
#
# Usage:  TEAM_ID=XXXXXXXXXX Scripts/app-store.sh [export|upload]
#
#         export (the default) leaves a signed installer package in build/app-store.
#         upload sends the build to App Store Connect. That does not submit it for
#         review; submitting is a separate step on the App Store Connect website.
#
# Apple refuses a build number it has already received, so raise
# CURRENT_PROJECT_VERSION in the Xcode project before uploading again.

set -euo pipefail

cd "$(dirname "$0")/.."

DESTINATION="${1:-export}"
case "$DESTINATION" in
    export|upload) ;;
    *) echo "usage: TEAM_ID=XXXXXXXXXX $0 [export|upload]" >&2; exit 64 ;;
esac
: "${TEAM_ID:?Set TEAM_ID to the 10-character team ID from developer.apple.com/account}"

OUT="build/app-store"
ARCHIVE="$OUT/PaneNotes.xcarchive"
rm -rf "$OUT"
mkdir -p "$OUT"

xcodebuild archive \
    -project PaneNotes.xcodeproj \
    -scheme PaneNotes \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$TEAM_ID"

# The App Store only takes sandboxed apps, and the migration file is what brings over
# notes written by a version that was not sandboxed.
APP="$ARCHIVE/Products/Applications/PaneNotes.app"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "com.apple.security.app-sandbox"
test -f "$APP/Contents/Resources/container-migration.plist"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>$DESTINATION</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>$TEAM_ID</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportPath "$OUT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -allowProvisioningUpdates
