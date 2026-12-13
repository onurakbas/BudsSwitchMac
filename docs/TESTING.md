# Testing on real earbuds

`swift test` covers the parsing and the connection logic. It can't tell you what a particular pair of earbuds
does. Use this checklist when you try a model that hasn't been tested, or a build that changes anything under
`Sources/BudsSwitchMac/Bluetooth/`.

Follow the log while you go:

```sh
tail -f ~/Library/Logs/BudsSwitchMac/budsswitch.log | grep -v DEBUG
```

Turn on **Debug logging** in Settings first (⌘, with the panel open), so the full log has everything if something looks wrong. Mask
the earbuds' name, address bytes and account values before sharing it.

## 1. Start

| Do | Expect in the log |
|---|---|
| Open the app | `started, version …`, then `asking for Bluetooth access` |
| Allow Bluetooth access if asked | `Bluetooth address of this Mac ends in XXXX`, `paired earbuds found: N` |

If the log stops at `asking for Bluetooth access`, the permission is still pending. Allow the app in
**System Settings › Privacy & Security › Bluetooth**, then open it again.

## 2. Connect

| Do | Expect in the log |
|---|---|
| Take the earbuds out and connect them to the Mac | `link up: <name>`, then `opening auto switch channel` |
| Wait about 7 seconds | `smep: service 'SPPSERVICE4' on RFCOMM channel N`, `smep: channel open`, `<name>: channel open` |

If it fails, you'll see `channel did not open: …` followed by `retrying in 2 s`. `0xE00002BC` usually means
the earbuds are asleep: wear them and play something. `service … not in the earbuds' SDP records` means the
model doesn't offer the service. With debug logging on, the next line lists the services it does offer.

## 3. The flag

| Do | Expect in the log |
|---|---|
| Wait 4 more seconds | `TX smep FC 0B 00 01 43 04 03 04 00 00 0B 02 1E AF CC (auto-switch flag)` and `auto-switch flag written (was: …)`, or `auto-switch flag already 2, not written` |
| – | Within a second, an `RX smep FC 53 … 45 02 05 4C 0B …` frame and `auto-switch flag: 2`. **This confirms the earbuds took the flag** |
| – | `state read requested`, then `battery left NN, right NN` and `left in ear, right in ear` |
| Open the panel | Both batteries, where each earbud is, and "Auto switch on" |

Lines that mean the model differs from what the app expects; please report them:

- `state frame does not list this Mac`
- `state-like frame with an unknown layout`
- `byte(s) on the auto switch channel were not part of an intact frame`
- `DEBUG unknown SMEP message` / `DEBUG unknown properties` (interesting, but harmless)

## 4. The phone

| Do | Expect |
|---|---|
| Play something on the Mac, then turn on the phone's Bluetooth | `connected devices: 2`, and no `link down` |
| Play a video on the phone | Audio moves to the phone. `audio owner: other device`. **No `link down` or `channel closed by the earbuds`** |
| Stop the video and play on the Mac | Audio comes back. `audio owner: this Mac` |
| Repeat a few times | Same each time |

For comparison, quit the app, reconnect the earbuds and try once more. Without the flag the Mac should be
dropped as soon as the phone plays.

## 5. The case

| Do | Expect |
|---|---|
| Put both earbuds in the case and close the lid | `left in case …, right in case`, `channel closed by the earbuds`, `link down` (a `retrying` line followed by `retry cancelled` is normal) |
| Wait at least 30 seconds, take them out | Steps 2 and 3 again, and the flag is written again |
| Play a video on the phone | As in step 4: the Mac stays connected |

## 6. Odds and ends

| Do | Expect |
|---|---|
| Turn on **Open at login** | BudsSwitchMac appears in System Settings › General › Login Items. If macOS wants approval, Settings says so |
| Turn the Mac's Bluetooth off and on | `link down`, then `link up` and a new session |
| Start the app while the earbuds are already connected | `link up` right away, then step 2 |
