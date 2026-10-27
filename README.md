# ReFocus

A modern macOS mixer for Focusrite Scarlett 1st Gen interfaces, which current versions of
macOS no longer support with Focusrite's own software.

ReFocus controls routing, the internal mixer, outputs, input switches and the monitor
section directly over USB, with no driver to install. It follows the feature set of
Scarlett MixControl and the look of Focusrite Control 2.

<img width="1375" height="719" alt="image" src="https://github.com/user-attachments/assets/2b94f07b-fac9-48dd-9f26-3e0015f4ce99" />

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
Focusrite and Scarlett are trademarks of Focusrite Audio Engineering Ltd, used here only
to say which hardware ReFocus works with.
