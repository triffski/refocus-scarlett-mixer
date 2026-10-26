#!/bin/sh
# Run the ScarlettKit tests with only the Command Line Tools installed.
#
# `swift test` builds every target, and the SwiftUI app needs the macOS 26.5 SDK
# (see build-app.sh), while the test macros only resolve reliably with the default SDK.
# So build just the test target, then run without rebuilding.
set -eu
cd "$(dirname "$0")/.."
swift build --target ScarlettKitTests
swift test --skip-build "$@"
