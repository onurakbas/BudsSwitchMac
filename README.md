# BudsSwitchMac

A small menu bar app that keeps your Mac connected to Galaxy Buds when your Samsung phone takes the audio.

Galaxy Buds can stay connected to a phone and a computer at the same time, but only if the computer has told
them it may. Samsung phones and Galaxy Books do this behind the scenes; a Mac never does, so as soon as the phone
starts playing, the earbuds drop the Mac. BudsSwitchMac sends the earbuds the same one-frame permission a
Samsung phone sends, every time they connect to the Mac. After that, sound moves between the phone and the Mac
the way Samsung's own "Auto switch" does, and the Mac stays connected. Like a Samsung tablet, the Mac also takes
the audio as soon as it starts playing, even from a phone that is still playing.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-dark.png">
    <img src="docs/images/menu-light.png" width="408" alt="The BudsSwitchMac menu: battery and place of each earbud, and auto switch turned on">
  </picture>
</p>

This is a macOS port of [BudsSwitch](https://github.com/furkanisikay/BudsSwitch) by Furkan IŞIKAY, which does the
same on Windows. The protocol work, the frames and the connection logic are his; see
[Credits](#credits).

## Status

- **Galaxy Buds3 (SM-R530):** tested on one pair, December 2026. The auto switch frame works: with the phone
  and the Mac both connected, audio moved between them in both directions, many times, and the Mac never
  dropped. Details in [docs/BUDS3-NOTES.md](docs/BUDS3-NOTES.md).
- **Galaxy Buds2 Pro:** the protocol was worked out on this model by BudsSwitch; not tested with this app.
- **Other Galaxy Buds** that offer the same Bluetooth service will probably work. Reports are welcome.

### Tested with

| Device | Model | Software |
|---|---|---|
| Galaxy Buds3 | SM-R530 | R530XXU0AZD2 |
| Galaxy S23 FE | SM-S711B | One UI with Galaxy Wearable |
| Galaxy Tab S9 FE | – | One UI with Galaxy Wearable |
| MacBook Pro 14-inch (M4 Pro, 2024) | Mac16,8, Broadcom BCM4388 Bluetooth | macOS 26.7 |

The earbuds kept two links at a time: the Mac in one, and the phone or the tablet in the other, whichever
Samsung's own switching picked. The Mac kept its link through all of it.

### What it costs the Mac

Measured on the MacBook Pro above with the earbuds connected: 0.0 % CPU when idle, about 50 MB of memory, and
about 3.5 s of CPU time over 12 minutes, most of it at launch and while the panel was open. It never polls; it
wakes on Bluetooth and Core Audio notifications. The log is small with debug logging off (the default) and is
capped at two files of 5 MB.

## Requirements

- macOS 14 or later
- Galaxy Buds paired with the Mac and with a Samsung phone
- On the phone, in Galaxy Wearable: **Auto switch to other devices** and **Seamless earbud connection** on

## Install

There is no signed release yet; build it yourself (takes about a minute):

```sh
git clone https://github.com/onurakbas/BudsSwitchMac.git
cd BudsSwitchMac
scripts/build-app.sh
cp -R build/BudsSwitchMac.app /Applications/
open /Applications/BudsSwitchMac.app
```

On first launch macOS asks for Bluetooth access. The app waits for that answer before doing anything else; if
the prompt got lost, allow BudsSwitchMac in **System Settings › Privacy & Security › Bluetooth** and open it
again. To keep it running, turn on **Open at login** in Settings.

## Using it

Click the earbuds icon in the menu bar to see both batteries, where each earbud is, which device is
playing, and whether auto switch is on. Hover over the auto switch line for when it was turned on.

The panel has nothing to configure. To open **Settings**, press ⌘, while the panel is open, or open
BudsSwitchMac again from Finder, Spotlight or Launchpad while it is running. Settings has Open at login,
Show in Dock, Debug logging, the log file, and Quit. With Show in Dock on, the app also gets a Dock icon
you can keep in the Dock; clicking it opens Settings. ⌘Q in the panel quits too.

The build is signed ad hoc, so after a rebuild macOS may ask for Bluetooth access again.

## What it does

When earbuds whose name contains "Buds" connect to the Mac:

1. It opens the earbuds' auto switch channel, an RFCOMM service found through SDP.
2. It listens for four seconds. If the earbuds have not said that this Mac's auto switch flag is 2, it writes
   the flag. If it has seen a phone's account value next to the Mac before, it writes that too, as BudsSwitch
   does.
3. It asks the earbuds for their current values (battery, where each earbud is).
4. It opens the earbuds' settings channel. In one case it sends one message there, described in the next
   section.
5. While the earbuds are connected, it tells them when this Mac starts and stops playing, the way a Samsung
   phone does (see below). If the earbuds still pause the Mac as they hand it the audio, it presses Play again.
6. The panel shows the battery of each earbud, whether it is in an ear or in the case, which device is
   playing, and what happened to the flag.

The app does nothing while the earbuds are away: no polling, no timers. It wakes up on Bluetooth connect and
disconnect notifications.

### Everything it ever sends to the earbuds

| Channel | Bytes | When |
|---|---|---|
| Auto switch | `FC 0B 00 01 43 04 03 04 00 00 0B 02 1E AF CC` (flag = 2) | Once per connection, unless the earbuds already reported 2 |
| Auto switch | `FC 0E 00 01 43 04 03 07 00 00 0B 02 01 hh ll …` (flag = 2 plus the account value of a phone seen before) | At most once per connection, only if such a value is known |
| Auto switch | `FC 06 00 01 44 00 02 9B 97 CC` (read, changes nothing) | Once per connection |
| Auto switch | `FC 0B 00 01 43 04 03 04 00 00 0C 01 EA 06 CC` / `… 0C 02 89 36 CC` (this Mac started / stopped playing) | When the Mac starts or stops playing to the earbuds. Captured from a Samsung phone, which sends the same on every play and pause; without it the earbuds pause the Mac before handing it the audio. Off with **Take the audio when this Mac plays** |
| Auto switch | `FC 04 00 01 71 87 5D CC` (message 0x71, "let me have the audio") | Just before "started playing", only when the earbuds say another device has the audio. Captured from a Samsung phone. Off with the same switch |
| Settings | `FD 04 00 71 02 … DD` (message 113, "this device is a phone") | Once per connection, only when the Mac holds an account value and is the only device connected. It lets two computers share the earbuds |

Nothing else can be sent. The Bluetooth layer accepts only the `Outgoing` enum in
[`Sources/Protocol/Smep.swift`](Sources/Protocol/Smep.swift), and these six cases are all it has. Settings
such as noise control, EQ or touch controls are not part of this version.

Outside the earbuds, the app sends one thing: a Play command to the Mac's Now Playing app (through
MediaRemote, as the media keys do) when the earbuds hand the Mac the audio within a few seconds of it starting
to play. Play is not play/pause, so a player that is already playing is left alone. Off with **Keep playing
after a switch**.

The flag lives in the earbuds' memory and is cleared when they power down in their case, which is why it is
written again on every connection.

## Log

`~/Library/Logs/BudsSwitchMac/budsswitch.log`, rotated to `budsswitch.1.log` at 5 MB. **Show in Finder** in Settings
reveals it.

- Always written: every frame on the auto switch channel in hex, both directions (`RX smep`, `TX smep`),
  connection events, and changes to the flag, battery, earbud places and audio owner.
- With **Debug logging** on (Settings), also written: raw Bluetooth chunks, every settings channel frame, a decoded line per
  frame, and every message or property the app does not understand (lines start with `DEBUG`).

The log contains your earbuds' name, the last bytes of Bluetooth addresses and an account value. Mask them
before posting the log anywhere public.

## Building and testing

```sh
swift test               # protocol and connection logic tests
swift build              # debug build
scripts/build-app.sh     # build/BudsSwitchMac.app, release, signed ad hoc
UNIVERSAL=1 scripts/build-app.sh   # arm64 + x86_64
```

The tests use frames captured from real earbuds: the two frames above, and BudsSwitch's sanitized Buds2 Pro
captures. They also drive a whole connection through the four-second rule, the account value and message 113
without any Bluetooth hardware.

To check a change to the panel without earbuds, a debug build can put it on screen with sample values
and save a screenshot. Liquid Glass is drawn by the window server, so this is a real window, not an
offscreen render:

```sh
scripts/preview-menu.sh dark connected menu.png   # light|dark, connected|waiting|failed|away
```

[docs/TESTING.md](docs/TESTING.md) is the checklist for trying a new model or a new build on real earbuds.

## How it is organized

```
Sources/Protocol/            pure Swift, no Bluetooth; everything here is unit tested
  Frame.swift                framing, CRC-16, receive buffer, hex
  Smep.swift                 auto switch messages, state and property parsing, what may be sent
  AutoSwitchSession.swift    what happens on one connection (port of BudsSwitch's BudsWatcher)
Sources/BudsSwitchMac/
  Bluetooth/                 IOBluetooth: connect notifications, SDP, RFCOMM channels
  App/                       menu bar panel, Settings window, open at login, log
Tests/ProtocolTests/
Support/Info.plist
Support/AppIcon.icon         app icon in Icon Composer format (foreground and background layers, with a
                             dark variant), compiled by actool in build-app.sh
scripts/build-app.sh         builds and signs the .app
scripts/stamp-sdk.sh         records the real SDK version in the binary (see below)
scripts/preview-menu.sh      screenshot of the panel with sample values
```

### Why the build script stamps the SDK version

SwiftPM writes the deployment target (macOS 14) into the binary as its SDK version too, even when it builds
with the macOS 26 SDK. macOS reads that number to decide which look an app was made for, so a plain
`swift build` binary runs in compatibility mode on macOS 26: the menu bar panel loses its Liquid Glass and
any `glassEffect` draws as flat grey. Xcode projects pass the real SDK version to the linker and never hit
this. `scripts/stamp-sdk.sh` fixes the binary after the build with `vtool`; `build-app.sh` and
`preview-menu.sh` both run it. If you run the binary some other way, stamp it first.

The app is not sandboxed, so it needs no Bluetooth entitlement. If you turn the sandbox on, add
`com.apple.security.device.bluetooth`.

## Differences from BudsSwitch

BudsSwitch is a full Windows app. This port covers only the part that keeps the computer connected, plus a
small status menu.

- **Not included:** the settings window (noise control, EQ, touch controls, fit test, find my earbuds), the
  "Connect" card that offers nearby earbuds, the connection history, battery notifications, and asking the
  earbuds over to this computer.
- **Bluetooth:** IOBluetooth instead of Winsock. The RFCOMM channel number comes from an SDP lookup, and
  writes are split to the channel's MTU.
- **Playback:** this app also tells the earbuds when the Mac starts and stops playing, and asks for the audio
  when another device has it, with two messages found in a capture of a Samsung phone. So the Mac can take the
  audio from a phone that is playing, as a Samsung tablet can. BudsSwitch doesn't send either.
- **Settings channel:** opened as in BudsSwitch, so message 113 can be sent, but nothing that arrives there is
  parsed.
- **Logging:** BudsSwitch logs summaries and leaves long values out. This app logs every auto switch frame in
  full, because it was written to find out how a new model behaves.
- **Unknown layouts:** a state frame in a different layout, a state frame that does not list this Mac, an
  unknown place value, or bytes that do not form a valid frame each get their own log line. Nothing is shown
  in the panel for values the app does not recognize.
- **Storage:** the account value seen next to the Mac is kept in user defaults instead of a file. The owner id
  is read but not stored, since only the Connect card used it.
- **Testability:** the connection logic is a plain Swift class with no Bluetooth or clock inside, so the tests
  can drive it event by event.

## Credits

- [BudsSwitch](https://github.com/furkanisikay/BudsSwitch) by Furkan IŞIKAY (AGPL-3.0): the protocol notes, the
  frames, the connection logic and the test captures this app is built on.
- [GalaxyBudsClient](https://github.com/timschneeb/GalaxyBudsClient) by Tim Schneeberger (GPL-3.0): message and
  model definitions, and notes on RFCOMM quirks on macOS. No code was copied.
- [galaxy-buds-multipoint](https://github.com/id6917824/galaxy-buds-multipoint) (MIT): how long the flag lasts,
  and how IOBluetooth behaves with Galaxy Buds.

Which message turns auto switch on was first worked out in
[GalaxyBudsClient #729](https://github.com/timschneeb/GalaxyBudsClient/pull/729). The playback and "take the
audio" messages were found by this project, in a Bluetooth capture of a Samsung phone talking to its own
earbuds.

## Disclaimer

This app talks to earbuds its users own, to make them work with a Mac the way they already work with Samsung
devices. It ships no Samsung code or firmware and only sends messages a Samsung phone sends itself. It is not
affiliated with, endorsed by, or supported by Samsung. A firmware update could stop it working at any time. It
comes as is, with no warranty; see [LICENSE](LICENSE).

"Galaxy Buds", "Galaxy" and "Samsung" are trademarks of Samsung Electronics.

## License

Copyright (C) 2026 onurakbas. macOS port of BudsSwitch, Copyright (C) 2026 Furkan IŞIKAY.

This program is free software: you can redistribute it and/or modify it under the terms of the GNU Affero
General Public License as published by the Free Software Foundation, version 3. It comes with no warranty. See
[LICENSE](LICENSE).
