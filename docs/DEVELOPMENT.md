# Development

## Building and testing

```sh
swift test               # protocol and connection logic tests
swift build              # debug build
scripts/build-app.sh     # build/BudsSwitchMac.app, release, signed ad hoc
UNIVERSAL=1 scripts/build-app.sh   # arm64 + x86_64
```

The tests use frames captured from real earbuds and a real phone: BudsSwitch's sanitized Buds2 Pro captures,
and the playback and "take the audio" frames from a Galaxy S23 FE talking to Buds3. They also drive a whole
connection through the four-second rule, the account value, message 113 and the playback messages without any
Bluetooth hardware.

The build is signed ad hoc, so after a rebuild macOS may ask for Bluetooth access again. Until that prompt is
answered the app waits; the log says so.

To check a change to the panel without earbuds, a debug build can put it on screen with sample values and save
a screenshot. Liquid Glass is drawn by the window server, so this is a real window, not an offscreen render:

```sh
scripts/preview-menu.sh dark connected menu.png   # light|dark, connected|waiting|failed|away
```

[TESTING.md](TESTING.md) is the checklist for trying a new model or a new build on real earbuds.

## Releases

[`.github/workflows/ci.yml`](../.github/workflows/ci.yml) runs the tests and builds a universal app on every push
and pull request; the disk image is kept as a workflow artifact. On a push to `main`, when the version in
`Support/Info.plist` (`CFBundleShortVersionString`) has no release yet and the signing secrets are set, the same
run signs the app with the Developer ID, has the disk image notarized, attests it and publishes the release. So
a new release is a change of that one number.

Locally, `scripts/package.sh` packs `build/BudsSwitchMac.app` into a disk image; with `SIGN_IDENTITY` and the
`NOTARY_*` variables set it signs and notarizes it too (see the comments at the top of the script).

## How it is organized

```
Sources/Protocol/            pure Swift, no Bluetooth; everything here is unit tested
  Frame.swift                framing, CRC-16, receive buffer, hex
  Smep.swift                 auto switch messages, state and property parsing, what may be sent
  AutoSwitchSession.swift    what happens on one connection (port of BudsSwitch's BudsWatcher)
Sources/BudsSwitchMac/
  Bluetooth/                 IOBluetooth: connect notifications, SDP, RFCOMM channels
  Audio/                     Core Audio: when the Mac starts and stops playing, and the Play fallback
  App/                       menu bar panel, Settings window, open at login, log
Tests/ProtocolTests/
Support/Info.plist
Support/AppIcon.icon         app icon in Icon Composer format (foreground and plate layers, with a dark
                             variant), compiled by actool in build-app.sh
scripts/build-app.sh         builds and signs the .app
scripts/package.sh           packs it into a .dmg, signed and notarized when the keys are set
scripts/stamp-sdk.sh         records the real SDK version in the binary (see below)
scripts/preview-menu.sh      screenshot of the panel with sample values
```

## Why the build script stamps the SDK version

SwiftPM writes the deployment target (macOS 14) into the binary as its SDK version too, even when it builds
with the macOS 26 SDK. macOS reads that number to decide which look an app was made for, so a plain
`swift build` binary runs in compatibility mode on macOS 26: the menu bar panel loses its Liquid Glass and any
`glassEffect` draws as flat grey. Xcode projects pass the real SDK version to the linker and never hit this.
`scripts/stamp-sdk.sh` fixes the binary after the build with `vtool`; `build-app.sh` and `preview-menu.sh`
both run it. If you run the binary some other way, stamp it first.

The app is not sandboxed, so it needs no Bluetooth entitlement. If you turn the sandbox on, add
`com.apple.security.device.bluetooth`.
