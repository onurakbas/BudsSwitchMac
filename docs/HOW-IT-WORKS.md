# How it works

## One connection, step by step

When earbuds whose name contains "Buds" connect to the Mac:

1. It opens the earbuds' auto switch channel, an RFCOMM service found through SDP.
2. It listens for four seconds. If the earbuds have not said that this Mac's auto switch flag is 2, it writes
   the flag. If it has seen a phone's account value next to the Mac before, it writes that too, as BudsSwitch
   does.
3. It asks the earbuds for their current values (battery, where each earbud is, the case).
4. It opens the earbuds' settings channel. In one case it sends one message there, described below.
5. While the earbuds are connected, it tells them when this Mac starts and stops playing, the way a Samsung
   phone does, and asks for the audio first when another device has it. If the earbuds still pause the Mac
   as they hand it the audio, it presses Play again.
6. The panel shows the battery of each earbud and the case, whether each earbud is in an ear or in the case,
   which device is playing, and what happened to the flag.

The app does nothing while the earbuds are away: no polling, no timers. It wakes up on Bluetooth connect and
disconnect notifications, and on Core Audio's notice that the Mac started or stopped playing.

The flag lives in the earbuds' memory and is cleared when they power down in their case, which is why it is
written again on every connection.

## Everything it ever sends to the earbuds

| Channel | Bytes | When |
|---|---|---|
| Auto switch | `FC 0B 00 01 43 04 03 04 00 00 0B 02 1E AF CC` (flag = 2) | Once per connection, unless the earbuds already reported 2 |
| Auto switch | `FC 0E 00 01 43 04 03 07 00 00 0B 02 01 hh ll …` (flag = 2 plus the account value of a phone seen before) | At most once per connection, only if such a value is known |
| Auto switch | `FC 06 00 01 44 00 02 9B 97 CC` (read, changes nothing) | Once per connection |
| Auto switch | `FC 0B 00 01 43 04 03 04 00 00 0C 01 EA 06 CC` / `… 0C 02 89 36 CC` (this Mac started / stopped playing) | When the Mac starts or stops playing media to the earbuds. A Samsung phone sends the same on every play and pause; without it the earbuds pause the Mac before handing it the audio. Off with **Take the audio when this Mac plays** |
| Auto switch | `FC 04 00 01 71 87 5D CC` (message 0x71, "let me have the audio") | Just before "started playing", only when the earbuds say another device has the audio. A Samsung phone sends it when it takes the audio from a device that is playing. Off with the same switch |
| Settings | `FD 04 00 71 02 … DD` (message 113, "this device is a phone") | Once per connection, only when the Mac holds an account value and is the only device connected. It lets two computers share the earbuds |

Nothing else can be sent. The Bluetooth layer accepts only the `Outgoing` enum in
[`Sources/Protocol/Smep.swift`](../Sources/Protocol/Smep.swift), and these six cases are all it has. Settings
such as noise control, EQ or touch controls are not part of this version.

"Started playing" means a media app started sending audio to the earbuds. Alert and notification sounds
(played by `systemsoundserverd`) and command line tools are ignored, so they never take the audio from the
phone. This needs macOS 14.2 or later; on 14.0 and 14.1 every sound counts.

Outside the earbuds, the app sends one thing: a Play command to the Mac's Now Playing app (through
MediaRemote, as the media keys do) when the earbuds hand the Mac the audio within a few seconds of it starting
to play. Play is not play/pause, so a player that is already playing is left alone. Off with **Keep playing
after a switch**.

How the two playback messages were found, and what the earbuds did with and without them, is in
[BUDS3-NOTES.md](BUDS3-NOTES.md).

## Log

`~/Library/Logs/BudsSwitchMac/budsswitch.log`, rotated to `budsswitch.1.log` at 5 MB. **Show in Finder** in
Settings › About reveals it.

- Always written: every frame on the auto switch channel in hex, both directions (`RX smep`, `TX smep`),
  connection events, and changes to the flag, battery, earbud places and audio owner.
- With **Debug logging** on, also written: raw Bluetooth chunks, every settings channel frame, a decoded line
  per frame, when the Mac starts and stops playing, and every message or property the app does not understand
  (lines start with `DEBUG`).

The log contains your earbuds' name, the last bytes of Bluetooth addresses and an account value. Mask them
before posting the log anywhere public.

## Differences from BudsSwitch

BudsSwitch is a full Windows app. This port covers the part that keeps the computer connected, plus a small
status menu, and adds taking the audio.

- **Not included:** the settings window (noise control, EQ, touch controls, fit test, find my earbuds), the
  "Connect" card that offers nearby earbuds, the connection history, battery notifications, and asking the
  earbuds over to this computer.
- **Playback:** this app also tells the earbuds when the Mac starts and stops playing, and asks for the audio
  when another device has it, with two messages found in a capture of a Samsung phone. So the Mac can take the
  audio from a phone that is playing, as a Samsung tablet can. BudsSwitch doesn't send either.
- **Bluetooth:** IOBluetooth instead of Winsock. The RFCOMM channel number comes from an SDP lookup, and
  writes are split to the channel's MTU.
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
