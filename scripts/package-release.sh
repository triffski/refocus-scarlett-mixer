#!/bin/sh
# Build ReFocus and zip it for a GitHub release: build/ReFocus-<version>.zip, plus its
# SHA-256 for the release notes. The version comes from build-app.sh's Info.plist.
set -eu
cd "$(dirname "$0")/.."

./scripts/build-app.sh >/dev/null

version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" build/ReFocus.app/Contents/Info.plist)
zip="build/ReFocus-$version.zip"
rm -f "$zip"
# ditto keeps the bundle's signature and extended attributes intact, unlike zip.
ditto -c -k --keepParent build/ReFocus.app "$zip"
codesign --verify --deep --strict build/ReFocus.app

echo "$zip"
shasum -a 256 "$zip"
