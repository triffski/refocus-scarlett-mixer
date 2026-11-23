# Contributing

## Testing on hardware

ReFocus is tested on the Scarlett 6i6 (1st Gen) only. The 8i6, 18i6, 18i8 and 18i20 use the
same protocol. Layouts are taken from the Linux driver but are untested.

If you own one, please take ReFocus for a spin and report your findings.

Open an issue with the **Hardware report** template and test with your model:

- if ReFocus finds the interface (the sidebar shows the model and "Connected")
- if each output plays what Routing says it should
- if the mixer faders, pan, mute and solo affect the right channels
- if the meters follow the right signals
- if the input switches and the monitor section work
- if anything stops responding, and what you were doing right before it occurred

Listen as you test - most 1st Gen Scarletts can't report their settings, so a wrong 
layout shows up as sound going to the wrong place rather than as an error.

If the interface stops responding, unplug it and plug it back in. 

## Code

- Build with `scripts/build-app.sh` and run the tests with `scripts/test.sh`.
- Protocol findings go in `NOTES.md`, along with how they were confirmed.
- Match the style of the surrounding code.
- The interface has no help text; controls should explain themselves.
