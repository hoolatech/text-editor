#!/bin/bash
#
# Builds PaneNotes.app with just the Swift toolchain. Apple's Command Line Tools
# are enough; the full Xcode app is not needed.
#
# Usage:  Scripts/build-app.sh [debug|release] [native|universal]
#
#         The default is a release build for this Mac's own kind of processor.
#         "universal" makes one app that runs on both Apple silicon and Intel Macs.
#
# Output: build/PaneNotes.app

set -euo pipefail

cd "$(dirname "$0")/.."

usage() {
    echo "usage: $0 [debug|release] [native|universal]" >&2
    exit 64
}

CONFIG="${1:-release}"
ARCHS="${2:-native}"
case "$CONFIG" in
    debug|release) ;;
    *) usage ;;
esac
case "$ARCHS" in
    native|universal) ;;
    *) usage ;;
esac

APP_NAME="PaneNotes"
BUNDLE_ID="com.hoolatech.PaneNotes"
VERSION="0.2"
BUILD_NUMBER="2"
MIN_MACOS="14.0"
APP="build/$APP_NAME.app"
ICON_PNGS="PaneNotes/Assets.xcassets/AppIcon.appiconset"

# Build first, so a failed build leaves the last good app in place.
if [[ "$ARCHS" == universal ]]; then
    # One build for each kind of processor, joined into a single program below.
    # (Building for both in one step needs the full Xcode app.)
    BINARIES=()
    for ARCH in arm64 x86_64; do
        swift build -c "$CONFIG" --arch "$ARCH"
        BINARIES+=("$(swift build -c "$CONFIG" --arch "$ARCH" --show-bin-path)/$APP_NAME")
    done
else
    swift build -c "$CONFIG"
    BINARIES=("$(swift build -c "$CONFIG" --show-bin-path)/$APP_NAME")
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [[ "$ARCHS" == universal ]]; then
    lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/$APP_NAME"
else
    cp "${BINARIES[0]}" "$APP/Contents/MacOS/$APP_NAME"
fi

# The icon: the PNG files from the asset catalog, packed into the one file macOS reads.
# The set has no 16 or 32 pixel image at 1x on purpose. With those two, macOS 26 shows
# the icon small on a grey square at those sizes. Without them it reduces a larger image.
ICON_WORK="$(mktemp -d)"
mkdir "$ICON_WORK/AppIcon.iconset"
cp "$ICON_PNGS"/icon_*.png "$ICON_WORK/AppIcon.iconset/"
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" "$ICON_WORK/AppIcon.iconset"
rm -rf "$ICON_WORK"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>$APP_NAME</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>$BUNDLE_ID</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$APP_NAME</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>$VERSION</string>
	<key>CFBundleVersion</key>
	<string>$BUILD_NUMBER</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.productivity</string>
	<key>LSMinimumSystemVersion</key>
	<string>$MIN_MACOS</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

# Sign for running without an Apple Developer ID (an "ad-hoc" signature) with the
# hardened runtime, as the Xcode project does. The App Sandbox is off: with an ad-hoc
# signature macOS would treat every new build as a different app and ask before
# letting it back into its own sandbox container.
codesign --force --sign - --options runtime "$APP"

echo "Built $APP"
