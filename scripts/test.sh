#!/bin/sh
# Run the ReFocusKit tests.
#
# With Xcode selected, plain `swift test` works. With only the Command Line Tools,
# `swift test` builds every target, and the SwiftUI app needs the macOS 26.5 SDK (see
# build-app.sh) while the test macros only resolve reliably with the default SDK; so build
# just the test target, then run without rebuilding.
set -eu
cd "$(dirname "$0")/.."
if xcode-select -p | grep -q Xcode; then
	swift test "$@"
else
	swift build --target ReFocusKitTests
	swift test --skip-build "$@"
fi
