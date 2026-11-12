# Contributing

## Testing on hardware

ReFocus is tested on the Scarlett 6i6 (1st Gen) only. The 8i6, 18i6, 18i8 and 18i20 use the
same protocol, with layouts taken from the Linux driver, but nobody has tried them yet.
If you own one, a report is the most useful thing you can send.

Open an issue with the **Hardware report** template and say, for your model:

- whether ReFocus finds the interface (the sidebar shows the model and "Connected")
- whether each output plays what Routing says it should
- whether mixer faders, pan, mute and solo affect the right channels
- whether the meters follow the right signals
- whether the input switches and the monitor section work
- anything that stops responding, and what you did just before

Most 1st Gen Scarletts can't report their settings, so a wrong layout shows up as sound
going to the wrong place rather than as an error. Listen as you test.

If the interface stops responding, unplug it and plug it back in.

## Code

- Build with `scripts/build-app.sh` and run the tests with `scripts/test.sh`.
- Protocol findings go in `NOTES.md`, with how they were confirmed.
- Match the style of the surrounding code.
- The interface has no help text; controls should explain themselves.
