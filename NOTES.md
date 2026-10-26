# Scarlett 6i6 Gen 1 — protocol notes

Device: USB `1235:8012`, bcdDevice `0x1100`. Tested on macOS (Darwin 27), Apple Silicon,
with no Focusrite driver installed.

Reference: Linux `sound/usb/mixer_scarlett.c` (copy in `reference/`). Its 6i6 table is
marked "untested"; findings below override it where they differ.

## Transport

- UAC2 class requests on EP0, recipient = interface, `wIndex = (unit << 8) | 0`.
- GET: `bmRequestType 0xA1`, SET: `0x21`. `bRequest 0x01` (CS_CUR), `0x03` (CS_MEM).
- `wValue = (control << 8) | channel`.
- `USBDeviceOpen` fails with `0xe00002c5` (exclusive access: AppleUSBAudio and
  MIDIServer hold the device). Control requests work anyway, no open needed.
- The Claude Code Bash sandbox blocks the IOKit user client (`0xe00002be`); run the
  tools outside it.

## Confirmed by ear

| Control | unit | control | channel | Result |
|---|---|---|---|---|
| Master volume (all outputs) | 0x0a | 0x02 | 0 | Works, S16 in 1/256 dB. Reads back. |
| Output 1 (L) source | 0x33 | 0x00 | 0 | Works. Source value 2 (PCM 3) silenced HP1 left. |

- Headphone jack 1 carries line outputs 1/2 (`0x33` channels 0/1), the pair Linux
  calls "Monitor".

## Writes accepted but no audible effect

- Volume on `0x0a`/`0x02` channels 3, 4 (Linux "Headphone"): stored and read back,
  but HP1 level did not change. Probably outputs 3/4, so not HP1. May also be
  overridden by front-panel knobs; untested.
- `0x33` channel 2 set to `-1` ("Off"): no effect on HP1 (that is output 3).

## Reads that do not reflect live state

- All routing reads (`0x33`, `0x34`, `0x32`) return 0 / sequential defaults
  regardless of what the device is doing (HP1 plays stereo while `0x33` ch 0 and 1
  both read 0). Writes to `0x33` read back as 0 too.
- Mixer matrix gains read 0 dB everywhere.
- Mute (`0x0a`/`0x01`) reads `0x0D00`: meaning unknown; possibly includes
  front-panel/knob-control flags.
- Reliable reads: clock source (`0x28`), sample rate (`0x29`), sync (`CS_MEM 0x3c/0x0002`),
  input switches (`0x01`, 1-byte), volumes after a write.

Conclusion: the app keeps its own full state and writes everything; it cannot
discover the device's current setup.

## Not yet tested

- Save to hardware: `CS_MEM` write, unit `0x3c`, `wValue 0x005a`, data `0xa5`.
- Mute semantics, matrix mixer, capture routing, input switches, clock source writes.
- Whether the front-panel knobs override output volumes 1–4.
