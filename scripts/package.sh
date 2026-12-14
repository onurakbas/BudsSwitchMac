#!/bin/zsh
# Packs build/BudsSwitchMac.app into build/BudsSwitchMac-<version>.dmg, with a link to Applications to drag it
# onto. Run scripts/build-app.sh first.
#
# With SIGN_IDENTITY set, the disk image is signed too. With NOTARY_KEY_PATH, NOTARY_KEY_ID and
# NOTARY_ISSUER_ID set (an App Store Connect API key), it is sent to Apple's notary service and the ticket is
# stapled, so the app opens without a Gatekeeper warning on any Mac.
set -euo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/build/BudsSwitchMac.app"
[[ -d "$APP" ]] || { echo "no $APP; run scripts/build-app.sh first" >&2; exit 1; }
VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")"
DMG="$ROOT/build/BudsSwitchMac-$VERSION.dmg"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "BudsSwitchMac" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi

if [[ -n "${NOTARY_KEY_PATH:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]]; then
  xcrun notarytool submit "$DMG" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" \
    --issuer "$NOTARY_ISSUER_ID" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

echo "packed: $DMG"
