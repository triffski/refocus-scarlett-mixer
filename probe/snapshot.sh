#!/bin/sh
# Print every control we know is safe to read, one per line, for diffing before/after
# a change on the hardware. Only reads that have already worked on this unit, or that
# MixControl itself issues. Never CS_MEM 0x0004 (hangs the device).
#
# Usage: snapshot.sh > before.txt; (change something); snapshot.sh > after.txt; diff ...

CTL="$(dirname "$0")/ctl"

get() { # label unit control channel len
	printf '%-22s ' "$1"
	"$CTL" get "$2" "$3" "$4" "$5" 2>&1 | sed 's/^unit [^:]*: //'
}

get "clock source" 0x28 0x01 0 1
get "sample rate" 0x29 0x01 0 4
printf '%-22s ' "sync"; "$CTL" memget 0x3c 0x0002 1 2>&1 | sed 's/^memget [^:]*: //'

for ch in 0 1 2 3 4 5 6; do
	get "mute ch$ch" 0x0a 0x01 $ch 2
	get "volume ch$ch" 0x0a 0x02 $ch 2
done

for ch in 1 2; do
	get "in$ch impedance" 0x01 0x09 $ch 1
	get "in$ch pad" 0x01 0x0b $ch 1
done
for ch in 3 4; do
	get "in$ch gain" 0x01 0x08 $ch 1
done

# Unit 0x14 (MixControl setMonPad / setMonMono) rejects reads on this unit (0xe000404f).
