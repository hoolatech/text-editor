#!/bin/bash
#
# Runs the tests.
#
# With the full Xcode app this is the same as `swift test`. With only Apple's Command
# Line Tools, SwiftPM does not look in the folder that holds the Testing framework,
# so this script points the compiler and linker at it.
#
# Usage:  Scripts/test.sh [extra `swift test` arguments]
#
# To also write pictures of the app for a visual check:
#         PANENOTES_SNAPSHOT_DIR=build/snapshots Scripts/test.sh

set -euo pipefail

cd "$(dirname "$0")/.."

DEVELOPER_DIR_PATH="$(xcode-select -p)"
FRAMEWORKS="$DEVELOPER_DIR_PATH/Library/Developer/Frameworks"
LIBRARIES="$DEVELOPER_DIR_PATH/Library/Developer/usr/lib"

if [[ "$DEVELOPER_DIR_PATH" == */CommandLineTools && -d "$FRAMEWORKS/Testing.framework" ]]; then
    exec swift test \
        -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
        -Xlinker -F -Xlinker "$FRAMEWORKS" \
        -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
        -Xlinker -rpath -Xlinker "$LIBRARIES" \
        ${1+"$@"}
else
    exec swift test ${1+"$@"}
fi
