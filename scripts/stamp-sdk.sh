#!/bin/zsh
# Records the real SDK version in a binary that SwiftPM built.
#
# SwiftPM writes the deployment target (macOS 14 here) as the binary's SDK version too, even when it builds
# with a newer SDK. macOS uses that number to decide which look an app was built for, so an app stamped
# "SDK 14" runs in compatibility mode on macOS 26: no Liquid Glass panel, and glassEffect drawn as flat grey.
# Xcode projects don't have this problem because Xcode passes the real SDK version to the linker.
#   scripts/stamp-sdk.sh <binary>
set -euo pipefail

BINARY="$1"
MIN="$(otool -l "$BINARY" | awk '/LC_BUILD_VERSION/{f=1} f&&/minos/{print $2; exit}')"
SDK="$(xcrun --sdk macosx --show-sdk-version)"
xcrun vtool -set-build-version macos "$MIN" "$SDK" -replace -output "$BINARY" "$BINARY" 2>/dev/null
codesign --force --sign - "$BINARY" >/dev/null 2>&1
echo "stamped $BINARY: minos $MIN, sdk $SDK"
