#!/bin/bash
# Checks the proof, and builds nits, monitor, follow, their helpers and the engine of the app into
# lyren/bin.
# Usage: scripts/lyren-build.sh PATH_TO_LYR
set -eu
[ $# = 1 ] || { echo "usage: scripts/lyren-build.sh PATH_TO_LYR" >&2; exit 2; }
lyr=$(realpath "$1")
cd "$(dirname "$0")/../lyren"
export LYREN_LD="$PWD/native/ld.sh"
"$lyr" task build
mkdir -p bin
# A new file each time, since macOS ends a program whose file is overwritten.
rm -f bin/*
cp .work/dev/app/{nits,monitor} bin/
cp .work/dev/app/headroom bin/dispsync-headroom
cp .work/dev/app/follow bin/dispsync-follow
cp .work/dev/app/sync bin/dispsync-sync
cp native/follow.sh bin/follow
cc -O2 -Wall native/ddc.c -o bin/dispsync-ddc -framework CoreFoundation -framework IOKit
