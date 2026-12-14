# Galaxy Buds3 notes

Everything BudsSwitch knows about the protocol was measured on one pair of Galaxy Buds2 Pro. This page records
what was different, or might have been different, on Galaxy Buds3 (SM-R530), and what one pair actually did.

Unless a line says otherwise, "seen" means one pair of Buds3, one Samsung phone and one MacBook Pro on
macOS 26, on 2026-12-13, over three connections in about 40 minutes. Account values, owner ids and address
bytes are left out on purpose.

## What was seen on Buds3

### The auto switch channel works as on Buds2 Pro

| | Buds2 Pro (BudsSwitch, galaxy-buds-multipoint) | Buds3 (seen) |
|---|---|---|
| SDP service | `SPPSERVICE4`, RFCOMM channel 29 | Same name, same channel |
| Settings service | UUID `2e73a4ad-…` | Same UUID, SDP name `GEARMANAGER`, RFCOMM channel 27 |
| MTU | – | 669 on both channels |
| Framing and CRC | `FC … CC`, CRC-16/0x1021 | Same; not one byte was thrown away in three connections |
| First frames after the channel opens | State frame "shortly after" | Only the connected device count (`021F`), twice. **No state frame came in the first four seconds on any of the three connections** |
| Answer to the flag write | Burst of state frames | One state frame 40–70 ms after the write, reporting flag 2 |
| State frame | `02 05 4C 0B`, 87 bytes, 30-byte records from offset 19 | Identical. This Mac's record was found by its address tail; flag, audio owner, account value and owner id sit at the same offsets |
| Account frame | Earbuds report the value back | Same: written once, reported back as held in the next state frame |
| Answer to the state read | 258 bytes | 258 bytes, properties start after the two echoed id bytes, as GalaxyBudsClient decodes it |
| Battery `0208`/`0209` | Percent | Percent |
| Places `0206`/`0207` | 1 in ear, 2 out, 3 open case, 4 closed case | All four seen with the same meaning. Putting them away read 3, then 4 for the right earbud, and the channel closed about a second later |

### Phone and Mac together

- With the phone and the Mac connected (`connected devices: 2`), playing a video on the phone moved the audio
  there (`audio owner: other device`) and playing on the Mac moved it back. Five moves in 30 seconds; the Mac's
  link never went down.
- After 90 seconds in the closed case, the earbuds came back to the Mac and the phone together. The app wrote
  the flag again, and the Mac stayed connected while the phone had the audio.
- **The earbuds pause the Mac when it takes the audio** (2026-12-14, macOS system log next to the app's log).
  If the phone had the audio in the last few seconds and the Mac starts playing, the earbuds send the Mac an
  AVRCP Pause about 0.6 s later, then hand it the audio 1 to 1.5 s after that. The player stays paused until
  play is pressed again. Seen four times out of four; the one time the phone had been quiet for minutes the
  audio moved at once with no pause. When the phone was still playing, the earbuds paused the Mac and kept the
  phone. Samsung devices presumably claim the audio another way first; that message is not known. The app
  sends the Now Playing app a Play command (MediaRemote) when the hand-over comes within 4 s of the Mac
  starting to play; Settings › Keep playing after a switch turns this off. Since the app also announces its
  playback (below), this is a fallback.
- **How a Samsung phone claims the audio** (btsnoop from the phone, 2026-12-14). On every play the phone
  writes `FC 0B xx 01 43 04 03 04 00 00 0C 01 EA 06 CC` to the auto switch channel, and on every pause the same
  with `0C 02` (`89 36`). It is the flag message's command with key `0C` instead of `0B`: 1 playing, 2 stopped.
  The earbuds hand the phone the audio about 0.4 s later. The app now sends the same two frames when this Mac
  starts and stops playing (Settings › Take the audio when this Mac plays). With the phone paused, the audio
  then moved to the Mac 0.02 to 0.07 s after the frame, and the earbuds sent no Pause (two tries out of two).
  With the phone still playing, that frame alone was not enough: the earbuds paused the Mac and kept the
  phone (two out of two).
- **Taking the audio from a device that is playing.** A second capture, with the phone taking the audio
  from the Mac while the Mac played, showed one more frame 90 to 230 ms before `0C 01`:
  `FC 04 xx 01 71 87 5D CC`, message `0x71` with no payload. The phone never sent it when nothing else was
  playing. The app sends it before `0C 01` when the earbuds say another device has the audio. With it, the
  audio moved from a playing phone to the Mac 0.3 s after the Mac started, and the Mac got no Pause (three out
  of three). The earbuds then paused the phone, as they do between Samsung devices.
- **Only media counts.** The first version announced every start of the Mac's output, so an alert sound
  took the audio from a playing phone, and the fallback then sent Play and started a paused Spotify. The app
  now asks CoreAudio which processes are playing (macOS 14.2 and later) and ignores `systemsoundserverd`
  (alerts, notifications) and processes with no bundle id (command line tools). Tried: `beep` and `afplay`
  left the phone playing; Spotify took the audio in 0.3 s.
- With a phone, a tablet and the Mac, the earbuds still held two links. The Mac kept the first slot with the
  flag at 2 the whole time; the second went to the phone or the tablet, whichever Samsung's own switching
  picked, each under its own address. The Mac's link never went down.
- Without the app (not tested here) the Mac is dropped as soon as the phone plays. That is the behavior
  BudsSwitch and galaxy-buds-multipoint describe.

### Things BudsSwitch never saw

- **Message type `42`** on the auto switch channel: `FC 06 xx 01 42 80 00 E1 1E CC`, arriving alongside
  property notifications whenever an earbud went in or out of an ear. The app ignores it. It goes to the debug
  log.
- **Properties `0228`, `0229`, `022A`** in a notification while the earbuds were put into the case
  (`022A` went 0 → 16), and `022F` next to the noise control properties. Meaning unknown.
- **`0204` and `0205` = 333** in the state read answer. GalaxyBudsClient lists 333 as the color id of a silver
  Buds3, so these are probably the left and right color.
- **A busy settings channel.** Right after it opens, the earbuds send messages 97 (58-byte status), 104, 194,
  205, 71 (452 bytes) and then 242 and 244 several times a second, 242 in frames of up to 521 bytes.
  BudsSwitch saw nothing like this on Buds2 Pro. The app does not parse any of it, and these frames are only
  logged with debug logging on.

### Not seen yet

- **Whether the flag survives the case.** Because no state frame arrives before the write, the log cannot
  show what the earbuds held on reconnecting; it says `was: unknown` each time. galaxy-buds-multipoint read
  in Buds2 Pro firmware that the flag is cleared at power-off. The app writes it on every connection either way.
- **Message 113.** It was never sent: the Mac held no account value while it was the only device connected.
  The two-computer case that needs it was not tried on Buds3.
- **Fragmented frames** on the auto switch channel. GalaxyBudsClient marks Buds3 as a model that sends them;
  none arrived there. The settings channel frames do carry the sequence bits.
- Calls, long sessions, two Macs, or a Mac and a Windows PC running BudsSwitch.

## What the sources say about Buds3

Read before the test, from GalaxyBudsClient (`Buds3DeviceSpec.cs`, `ExtendedStatusUpdateDecoder.cs`,
`MultipointPatcher.cs`) and galaxy-buds-multipoint:

- GalaxyBudsClient only uses the auto switch channel on models that support renaming, and Buds3 does. That
  pointed to the channel being there, which it was.
- The long status message on the settings channel has a different layout from Buds2 Pro: its revision numbers
  start over at 1 and the charging bits sit elsewhere. Buds3 also does not answer the version request. None of
  this matters to the app today, since it reads nothing on that channel.
- Buds3 has no conversation detection, encodes touch-and-hold differently, and supports fragmented messages,
  seamless connection and the spatial sensor.
- The rule behind message 113 and the account value (a "computer" is never kept next to another "computer";
  a computer next to a phone is kept when it holds an account value) was read from Buds2 Pro firmware
  R510XXU0AZD1. Buds3 firmware was not read.

## macOS behaviors worth knowing

- **SDP.** A query filtered by UUID silently fails since macOS 13 (GalaxyBudsClient), so the app runs an
  unfiltered one. On macOS 26 that query timed out after six seconds on every connection, but the records
  macOS had cached were correct. Opening a channel therefore takes about seven seconds after the link comes up.
- **Opening a channel** can report an error while the channel is in fact open (GalaxyBudsClient). The app
  checks `isOpen()` too.
- **Sleeping earbuds** refuse the channel with `0xE00002BC` (galaxy-buds-multipoint). The app retries after
  2, 4, 8, 16 and 32 seconds, then waits for the next connection.
- **`IOBluetoothDevice.isConnected()`** can say false during a working session (galaxy-buds-multipoint). The app
  goes by connect and disconnect notifications instead.
- **Order of events when the earbuds go into the case.** The channel closes about 15 ms before macOS reports
  the link down, so a retry gets queued and then cancelled. The log shows both lines.
- **Bluetooth permission.** The first IOBluetooth call blocks until the permission prompt is answered.
- **One owner per channel.** Only one program can hold the settings channel. If GalaxyBudsClient is running on
  the same Mac, that channel won't open. Auto switch is not affected.
