# Scarlett 6i6 Gen 1 — protocol notes

Device: USB `1235:8012`, bcdDevice 1100 (`0x044c`), Focusrite's firmware 1100. Tested on macOS (Darwin 27), Apple Silicon,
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
| Output 1 (L) source = Mix A | 0x33 | 0x00 | 0 | Value 18. HP1 left played Mix A. |
| Mixer slot 1 input | 0x32 | 0x06 | 0 | Set to PCM 1 (value 0). |
| Mixer gain slot 1 → Mix A | 0x3c | **0x01** | 0 | 0 dB: left played PCM 1. −128 dB: left went silent. MixControl's control number is right. |

- Headphone jack 1 carries line outputs 1/2 (`0x33` channels 0/1), the pair Linux
  calls "Monitor".
- Headphone jack 2 carries line outputs 3/4 (`0x33` channels 2/3). Tested by ear: Mix A
  routed only to outputs 3/4 played in HP2, and muting outputs 3/4 (`0x0a`/`0x01`
  channels 3/4) silenced it. So each jack follows its pair's source, level and mute,
  plus its own analog knob; there are no separate headphone destinations.
- With outputs 3/4 set to Off (`0x33` value `-1`) and Mix A on outputs 1/2, HP2 played
  Mix A very faintly: analog leakage from outputs 1/2, not routing. Off otherwise
  silenced the outputs.

| Output 1 mute | 0x0a | 0x01 | 1 | 1 = muted (left went silent), 0 = unmuted. Only the low byte is the flag: reads return `xx 0d`, the `0d` is constant. |

## Hazard: requests that hang the device

- `CS_MEM` GET unit 0x3c `wValue 0x0004` (MixControl `getMonPot`, 4 bytes) stalled
  (`0xe0004051`). Afterwards every control request failed with `0xe00002ed` (not
  responding) although the device stayed enumerated. Do not send it. Recovery: power-cycle.

- CUR GET on unit 0x14 (MixControl `getMonPad`, `setMonMono` targets) fails with
  `0xe000404f`, but the device keeps responding. Unit 0x14 probably belongs to other models.

## Front-panel controls

- The Monitor knob only affects the main (line) outputs; the two headphone knobs are
  separate and analog.
- Turning the Monitor knob fully down changed nothing in any safe read (`probe/snapshot.sh`:
  clock, sync, all output volumes and mutes, input switches). Its position is only exposed
  by the `CS_MEM 0x0004` read that hangs the unit.
- The Monitor knob is hardwired to the main outputs. It kept working (by ear, main out
  via TS adapter) after each of: knob mask `CS_MEM 0x000a` = `03 00 00 00`, mask cleared to
  `00 00 00 00`, 0 dB written to outputs 1–2, master gain/mute written, output mute written,
  and the app's full 196-write setup. So the mask has no effect on the 6i6 and the app
  never sends it there (`DeviceModel.hasKnobAssignment`). Software output gain sits before
  the knob.
- MixControl does not apply the knob in software: `updateMonitorControls` polls
  `CS_MEM 0x0004` (byte 0 = knob attenuation, bytes 2/3 = dim/mute switches) only to
  mirror the hardware in its UI.
- It only does so on the 18i20: `FFBaseDescriptor::canHWControl()` returns false and only
  `Saffire18i20Descriptor` overrides it to true; the base `FFBaseDevice::updateMonitorControls`
  is empty. So on the 6i6 (and 8i6, 18i6, 18i8) the knob is analog after the converters and
  no software, MixControl included, can follow it. The 0x0004 read hangs the 6i6.

## Meters (CS_MEM GET on unit 0x3c)

Same requests as MixControl `getMeters`; all safe on the 6i6 (device stays responsive).
Values are little-endian 16-bit linear peak, full scale `0xffff` (input 2 read `fe ff`
while clipping). MixControl shifts right by 4.

| wValue | Asked | 6i6 returns | Contents |
|---|---|---|---|
| 0x0000 | 36 bytes | 12 | Hardware inputs: Analogue 1–4, S/PDIF L/R. Tracked a live signal on 1/2. |
| 0x0001 | 16 | 16 | Mix buses A–H. Mix A L/R tracked inputs 1/2 once mixed in. |
| 0x0003 | 12 | 12 | Playback 1–6. Tracked audio playing from the Mac. |

## Writes accepted but no audible effect

- Volume on `0x0a`/`0x02` channels 3, 4 (Linux "Headphone"): stored and read back,
  but HP1 level did not change. They are outputs 3/4, which feed HP2, not HP1.
- `0x33` channel 2 set to `-1` ("Off"): no effect on HP1 (that is output 3, on HP2).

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

## From Scarlett MixControl 1.10.6 (disassembly)

MixControl (x86_64, symbols not stripped) talks to the device directly over IOKit with
the same encoding as Linux: `0x21`/`0xa1`, `wValue = control << 8 | channel`,
`wIndex = unit << 8`. The binary is in `Sources/mixcontrol/` (git-ignored). Function
names below are its `MacHWDevice` methods.

| Function | Request | Matches Linux? |
|---|---|---|
| `routeChannel` | CUR unit 0x33 (outputs), 0x34 (capture), 0x32 ctl 0x06 (mixer inputs); channel = destination, value = source | Yes |
| `setChannelGain` | CUR mixer unit, **control 0x01**, channel = input × 8 + mix, value = whole dB << 8 | **No**: Linux 6i6 uses control 0x00 |
| `setDacGain` / `setMonitorGain` | CUR 0x0a ctl 0x02, channel = output + 1 | Yes |
| `setDACMute` | CUR 0x0a ctl 0x01, channel = output + 1 | Yes |
| `setInputMode` / `setInputPad` / `setInputGain` | CUR 0x01 ctl 0x09 / 0x0b / 0x08, channel = input + 1 | Yes |
| `setMonitorGainSet` | MEM mixer wValue 0x000a, 4-byte bitmask of outputs on the monitor knob | Not in Linux |
| `setMonitorSwitchSet` | MEM mixer wValue 0x000b and 0x000c, same bitmask (mute/dim switch targets) | Not in Linux |
| `setMonitorMute(m, hw)` | hw: MEM wValue 0x0005, 1 byte. else CUR 0x0a ctl 0x01 ch 0 | Partly |
| `setMonitorDim(d, hw)` | hw: MEM wValue 0x0006, 1 byte. else master gain = 0xebd8 (−20.2 dB) or 0 | Not in Linux |
| `getMonPot` / `getMonitorControls` | MEM GET wValue 0x0004, 4 bytes; byte 0 = knob attenuation in dB | Not in Linux |
| `setMonPad` | CUR unit 0x14 wValue 0x0108, 1 byte | Not in Linux |
| `setMonMono` | CUR unit 0x14 wValue 0x0a01–0x0a05 (output pairs), 1 byte | Not in Linux |
| `saveSettingsToFlash` | MEM mixer wValue 0x005a, data `a5` | Yes |

The mixer unit ID comes from the USB descriptors; the sync read on 0x3c working
suggests it is 0x3c, as in Linux.

MixControl's preset format (`Default.6i6`, XML) models routing as
`srcType srcIdx dstType dstIdx` crosspoints. Types: 0 analog, 2 S/PDIF, 3 DAW
(playback as source, recording as destination), 5 mix (source) / mixer input
(destination), 6 off. Mixer faders are stored as 0–1 positions, not dB.

Focusrite Control 3.27 and Focusrite Control 2 (1.1210) list the Gen 1 Scarletts
only as unsupported devices; they hold no Gen 1 protocol.

## Not yet tested

- Save to hardware: `CS_MEM` write, unit `0x3c`, `wValue 0x005a`, data `0xa5`.
- Capture routing, input switches, clock source writes.
- Whether Linux's control 0x00 for mixer gains does anything at all.
- 18i20 knob read-back: `CS_MEM 0x0004`, 4 bytes, byte 0 = attenuation, byte 2 = mute,
  byte 3 = dim (mapped from MixControl's `IFFMonitor` vtable: slots 0xb0/0xb8/0xc0 =
  setGainFromHW/setMuteFromHW/setDimFromHW). The app polls it at ~5 Hz only on an 18i20
  with Front panel on, and mirrors it read-only in the Monitor panel.
- Everything on models other than the 6i6.

## Headphones on other 1st Gen models (speculation, untested)

The 6i6 has no headphone destinations of its own: each jack plays an analog output pair
(see "Confirmed by ear"). The routing tables from Linux and MixControl list only analog,
S/PDIF and ADAT outputs for every 1st Gen model, so the same is probably true of all of
them: a headphone jack follows one analog pair's source, level and mute, plus its own
analog knob. Which pair each jack follows is not known for any model but the 6i6, and
ReFocus's pair names for those models come from Linux, not from tests:

- 8i6: pairs named "Main Outputs" and "Headphones". With two rear line outputs and one
  headphone jack, outputs 3/4 may feed only the headphones, unlike the 6i6.
- 18i6: same names as the 8i6; how its headphone jack(s) map to outputs 1–4 is unknown.
- 18i8: "Main Outputs", "Headphones 1", "Headphones 2". Linux gives each headphone jack
  its own pair, so they may not share the main outputs as Headphones 1 does on the 6i6.
- 18i20: named as line pairs only ("Line 3–4" to "Line 9–10"). Its two headphone jacks
  probably mirror two of those pairs; which two is unknown, so no pair mentions them.

To check a model: route a mix to one pair only, listen on each headphone jack, then mute
that pair. Name the pairs after what they feed, as on the 6i6.
