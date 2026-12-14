#!/bin/zsh
# Builds build/BudsSwitchMac.app from the Swift package and signs it.
#   scripts/build-app.sh            release build for this Mac's architecture, signed ad hoc
#   UNIVERSAL=1 scripts/build-app.sh  arm64 + x86_64 (needs full Xcode)
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh   signed for distribution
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

# The app icon: Support/AppIcon.icon (Icon Composer format) compiled into Assets.car, which macOS 26 renders
# as Liquid Glass with its dark and tinted variants, plus AppIcon.icns for macOS 14 and 15.
ICON_BUILD="$(mktemp -d)"
xcrun actool "$ROOT/Support/AppIcon.icon" --compile "$ICON_BUILD" --platform macosx \
  --minimum-deployment-target 14.0 --app-icon AppIcon \
  --output-partial-info-plist "$ICON_BUILD/partial.plist" --output-format human-readable-text >/dev/null
cp "$ICON_BUILD/Assets.car" "$ICON_BUILD/AppIcon.icns" "$APP/Contents/Resources/"
rm -rf "$ICON_BUILD"

# The app is not sandboxed, so no com.apple.security.device.bluetooth entitlement is needed.
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  # Developer ID with the hardened runtime and a secure timestamp: what notarization asks for.
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP/Contents/MacOS/BudsSwitchMac"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  # Ad hoc signature: enough to run locally and for the Bluetooth permission prompt.
  # Every rebuild changes it, so macOS may ask for Bluetooth access again.
  codesign --force --sign - --timestamp=none "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"

echo "built: $APP"
