# ReFocus

ReFocus is a modern macOS mixer built for 1st Gen Focusrite Scarlett audio interfaces, which are no longer supported by the official MixControl software. It controls routing, the internal mixer, outputs, input switches and monitor section directly over USB, with no driver installation needed.

The goal is to make the functionality of MixControl available in modern versions of MacOS, with aesthetics closer to Focusrite's more modern mixer apps.
<br>


![The ReFocus mixer](docs/screenshots/89-output-pair-names/mixer-1400x800.png)

| Model | Status |
|---|---|
| Scarlett 6i6 (1st Gen) | Tested |
| Scarlett 8i6, 18i6, 18i8, 18i20 (1st Gen) | Untested: same protocol, layouts from the Linux driver |

Later Scarletts (2nd Gen onwards) use a different protocol and won't work.

## Features

- Four stereo mixes with level, pan, mute, solo and pre-fade listen on every channel,
  linked stereo pairs, and names for channels and mixes
- Live meters with peak hold and clip lights
- Routing of every output and every channel recorded by the computer, with DAW Tracking and
  Direct Monitoring presets
- Monitor section: level, dim, mute, left/right mute and mono on the output pairs you choose,
  or on single outputs with a pair unlinked, and presets
- Input switches (INST, PAD, HI GAIN) on the mixer strips
- Sample rate and clock source
- Presets saved as files, and the setup saved to the interface itself
- Zoom from 75% to 150%
- A menu bar panel with the monitor controls and each output pair's level, mute and meter,
  which can replace the Dock icon
- Opens at login if you like, and tells you when a new version is out
- Firmware version and serial number of the connected interface
- Asks before replacing the setup on an interface it hasn't set up before

## Install

Requires a Mac with Apple Silicon and macOS 14 or later.

With [Homebrew](https://brew.sh):

```sh
brew install --cask triffski/tap/refocus
```

Or download `ReFocus-<version>.zip` from [Releases](../../releases), unzip it and move
`ReFocus.app` to Applications.

Quit Focusrite's own software before using ReFocus. ReFocus doesn't need it, and the two
would overwrite each other's settings.

## How it works

1st Gen Scarletts can't report their routing or mixer settings, so ReFocus keeps the
setup itself, saved per model, and sends all of it to the interface whenever it connects.
Changes made with other software while ReFocus isn't running are replaced on the next
connection. Use **Save to Hardware** to make the interface start up with the current
setup when no computer is attached.

## Build

Requirements: 
- macOS 14 or later
- Xcode Command Line Tools

```sh
scripts/build-app.sh      # builds build/ReFocus.app
scripts/test.sh           # runs the ReFocusKit tests
```

- `Sources/ReFocusKit`: the device protocol and setup model.
- `Sources/ReFocusApp`: the SwiftUI app.
- `Sources/refocus`: a command-line tool (`refocus status`, `refocus apply <preset.json>`).
- `NOTES.md`: what is known about the protocol and how it was confirmed.

## Contributing

Reports from owners of the untested models are the most useful help. See
[CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE).

## Trademarks

ReFocus is an independent project, not affiliated with or endorsed by Focusrite. 
Focusrite, Scarlett and MixControl are trademarks of Focusrite Audio Engineering Ltd, used here only to reference compatible hardware.
