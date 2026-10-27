# ReFocus

ReFocus is a modern macOS mixer built for 1st Gen Focusrite Scarlett audio interfaces, which are no longer supported by the official MixControl software. 

It controls routing, the internal mixer, outputs, input switches and monitor section directly over USB, with no driver installation needed.

The goal is to make the functionality of Scarlett MixControl available in modern versions of MacOS, with a look closer to Focusrite Control 2. A brushed metal skin pack is as yet unconfirmed.
<br>

| Model | Status |
|---|---|
| Scarlett 6i6 (1st Gen) | Tested |
| Scarlett 8i6, 18i6, 18i8, 18i20 (1st Gen) | Untested: same protocol, layouts from the Linux driver |

## Build

Needs macOS 14 or later and the Xcode Command Line Tools.

```sh
scripts/build-app.sh      # builds build/ReFocus.app
scripts/test.sh           # runs the ReFocusKit tests
```

- `Sources/ReFocusKit`: the device protocol and setup model.
- `Sources/ReFocusApp`: the SwiftUI app.
- `Sources/refocus`: a command-line tool (`refocus status`, `refocus apply <preset.json>`).
- `NOTES.md`: what is known about the protocol and how it was confirmed.

## Trademarks

ReFocus is an independent project, not affiliated with or endorsed by Focusrite.

Focusrite, Scarlett and MixControl are trademarks of Focusrite Audio Engineering Ltd, used here only to reference compatible hardware.
