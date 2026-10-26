#!/bin/sh
# Build the app and save screenshots of every page into docs/screenshots/NN-<label>/.
# The app renders its own window (no Screen Recording permission needed) and does not
# touch the device while doing so.
#
# Usage: scripts/snapshot.sh <label> [sizes]     e.g. scripts/snapshot.sh fader-fix
#        sizes defaults to 880x560,1400x800 (the minimum window and a large one)
set -eu
cd "$(dirname "$0")/.."

label=${1:?usage: snapshot.sh <label> [sizes]}
sizes=${2:-880x560,1400x800}

./scripts/build-app.sh >/dev/null

# Strip leading zeros: shell arithmetic reads "08" as invalid octal.
last=$(ls -d docs/screenshots/[0-9][0-9]-* 2>/dev/null | sed -E 's#.*/0*([0-9]+)-.*#\1#' | sort -n | tail -1)
next=$(printf '%02d' $(( ${last:-0} + 1 )))
out="docs/screenshots/$next-$label"
mkdir -p "$out"

SCARLETT_SNAPSHOT="$PWD/$out" SCARLETT_SNAPSHOT_SIZES="$sizes" \
	"build/Scarlett Mixer.app/Contents/MacOS/ScarlettMixer"
echo "$out"
ls "$out"
