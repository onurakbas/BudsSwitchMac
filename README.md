<h1 align="center">BudsSwitchMac</h1>

<p align="center">
  Galaxy Buds that switch between your Samsung phone and your Mac,<br>
  the way they already switch between Samsung devices.
</p>

<p align="center">
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white">
  <img alt="Swift 5.10" src="https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white">
  <img alt="Tested on Galaxy Buds3" src="https://img.shields.io/badge/tested%20on-Galaxy%20Buds3-1428A0">
  <a href="LICENSE"><img alt="License: AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.gif">
    <img src="docs/images/panel-light.gif" width="408" alt="The BudsSwitchMac panel opening: battery of each earbud and the case, and auto switch turned on">
  </picture>
</p>

## The problem

Galaxy Buds can stay connected to a phone and a computer at the same time, but only if the computer has told
them it may. Samsung phones, tablets and Galaxy Books do this behind the scenes. A Mac never does, so the moment
your phone plays something, the earbuds drop the Mac, and getting them back means a trip to the Bluetooth menu.

## What BudsSwitchMac does

- **Keeps the Mac connected.** Every time the earbuds connect, it sends them the same one-message permission a
  Samsung phone sends. Your phone can take the audio and the Mac stays connected.
- **Takes the audio back.** Press play on the Mac and the sound moves to it within a fraction of a second,
  even if the phone is still playing. The last device to start playing wins, as between Samsung devices.
- **Doesn't leave your music paused.** If the earbuds pause the Mac while handing it the audio, the app
  presses Play again. Notification sounds never take the audio from your phone.
- **Shows what's going on.** A small menu bar panel with the battery of each earbud and the case, where each
  earbud is, and which device is playing.

It runs quietly in the menu bar: no polling, 0 % CPU when idle, about 50 MB of memory.

## How it works

```mermaid
sequenceDiagram
    participant Mac as Mac with BudsSwitchMac
    participant Buds as Galaxy Buds
    participant Phone as Samsung phone
    Mac->>Buds: auto switch is allowed for this Mac
    Note over Mac,Phone: both stay connected
    Phone->>Buds: I'm playing
    Buds-->>Phone: audio
    Mac->>Buds: let me have the audio, I'm playing
    Buds-->>Mac: audio, about 0.3 s later
    Buds-->>Phone: pause
```

All of it happens on the earbuds' own auto switch channel, with messages a Samsung phone sends itself. The two
playback messages were found in a Bluetooth capture of a Galaxy phone. The full list of what the app sends,
byte by byte, is in [How it works](docs/HOW-IT-WORKS.md).

## Get started

You need macOS 14 or later, and Galaxy Buds paired with the Mac and with a Samsung phone. On the phone, in
Galaxy Wearable, turn on **Auto switch to other devices** and **Seamless earbud connection**.

**Download:** get `BudsSwitchMac-<version>.dmg` from the
[latest release](https://github.com/onurakbas/BudsSwitchMac/releases/latest), open it and drag BudsSwitchMac
into Applications. Releases are signed with a Developer ID and notarized by Apple, and run on Apple silicon and
Intel Macs. To check that a disk image was built from this repository by GitHub Actions:

```sh
gh attestation verify BudsSwitchMac-<version>.dmg --repo onurakbas/BudsSwitchMac
```

**Or build it yourself**, which takes about a minute:

```sh
git clone https://github.com/onurakbas/BudsSwitchMac.git
cd BudsSwitchMac
scripts/build-app.sh
cp -R build/BudsSwitchMac.app /Applications/
open /Applications/BudsSwitchMac.app
```

On first launch macOS asks for Bluetooth access, and the app waits for that answer. If the prompt got lost,
allow BudsSwitchMac in **System Settings › Privacy & Security › Bluetooth** and open it again.

## Using it

Click the earbuds icon in the menu bar for the panel. There is nothing to set up in it.

For **Settings**, press ⌘, while the panel is open, or open BudsSwitchMac again from Finder or Spotlight:

| Tab | What's there |
|---|---|
| General | Open at login, Show in Dock |
| Audio | Take the audio when this Mac plays, Keep playing after a switch |
| Animations | Each of the panel's animations, on or off |
| About | Version, debug logging, the log file, Quit |

## Status

Tested in December 2026 with:

| Device | Model | Software |
|---|---|---|
| Galaxy Buds3 | SM-R530 | R530XXU0AZD2 |
| Galaxy S23 FE | SM-S711B | One UI with Galaxy Wearable |
| Galaxy Tab S9 FE | – | One UI with Galaxy Wearable |
| MacBook Pro 14-inch (M4 Pro, 2024) | Mac16,8 | macOS 26.7 |

Audio moved between the Mac and the phone in both directions, many times, and with the tablet in play too the
Mac never dropped. The earbuds hold two links at a time: the Mac kept one, and the phone or the tablet had the other,
whichever Samsung's own switching picked. What was seen on Buds3, including what the earbuds do with and
without each message, is in [Buds3 notes](docs/BUDS3-NOTES.md).

Galaxy Buds2 Pro is where BudsSwitch worked the protocol out; it hasn't been tried with this app. Other Galaxy
Buds that offer the same Bluetooth service will probably work. Reports are welcome, with the log from
**Settings › About › Show in Finder**.

## More

- [How it works](docs/HOW-IT-WORKS.md): every message the app sends, the log, and how it differs from BudsSwitch
- [Buds3 notes](docs/BUDS3-NOTES.md): what one pair of Buds3 actually did
- [Development](docs/DEVELOPMENT.md): building, tests, the panel preview, how the code is organized
- [Testing checklist](docs/TESTING.md): trying a new model or build on real earbuds

## Credits

BudsSwitchMac is a macOS port of [BudsSwitch](https://github.com/furkanisikay/BudsSwitch) by Furkan IŞIKAY, which
does the same on Windows. The protocol notes, the frames, the connection logic and the test captures this app is
built on are his.

- [GalaxyBudsClient](https://github.com/timschneeb/GalaxyBudsClient) by Tim Schneeberger (GPL-3.0): message and
  model definitions, and notes on RFCOMM quirks on macOS. No code was copied. Which message turns auto switch on
  was first worked out in [GalaxyBudsClient #729](https://github.com/timschneeb/GalaxyBudsClient/pull/729).
- [galaxy-buds-multipoint](https://github.com/id6917824/galaxy-buds-multipoint) (MIT): how long the flag lasts,
  and how IOBluetooth behaves with Galaxy Buds.

The playback and "take the audio" messages were found by this project, in a Bluetooth capture of a Samsung phone
talking to its own earbuds.

## Disclaimer

This app talks to earbuds its users own, to make them work with a Mac the way they already work with Samsung
devices. It ships no Samsung code or firmware and only sends messages a Samsung phone sends itself. It is not
affiliated with, endorsed by, or supported by Samsung. A firmware update could stop it working at any time. It
comes as is, with no warranty.

"Galaxy Buds", "Galaxy" and "Samsung" are trademarks of Samsung Electronics.

## License

Copyright (C) 2026 onurakbas. macOS port of BudsSwitch, Copyright (C) 2026 Furkan IŞIKAY.

This program is free software: you can redistribute it and/or modify it under the terms of the GNU Affero
General Public License as published by the Free Software Foundation, version 3. It comes with no warranty. See
[LICENSE](LICENSE).
