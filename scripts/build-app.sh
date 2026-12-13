#!/bin/zsh
# Builds build/BudsSwitchMac.app from the Swift package and signs it ad hoc.
#   scripts/build-app.sh            release build for this Mac's architecture
#   UNIVERSAL=1 scripts/build-app.sh  arm64 + x86_64 (needs full Xcode)
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

APP="$ROOT/build/BudsSwitchMac.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/BudsSwitchMac" "$APP/Contents/MacOS/BudsSwitchMac"
"$ROOT/scripts/stamp-sdk.sh" "$APP/Contents/MacOS/BudsSwitchMac"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad hoc signature: enough to run locally and for the Bluetooth permission prompt.
# The app is not sandboxed, so no com.apple.security.device.bluetooth entitlement is needed.
# Every rebuild changes the signature, so macOS may ask for Bluetooth access again.
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --verbose=1 "$APP"

echo "built: $APP"
