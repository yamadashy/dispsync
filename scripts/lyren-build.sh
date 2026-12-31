#!/bin/bash
# Checks the proof, and builds nits, monitor, follow and their helpers into lyren/bin.
# Usage: scripts/lyren-build.sh PATH_TO_LYR
set -eu
[ $# = 1 ] || { echo "usage: scripts/lyren-build.sh PATH_TO_LYR" >&2; exit 2; }
lyr=$(realpath "$1")
cd "$(dirname "$0")/../lyren"
"$lyr" task build
mkdir -p bin
# A new file each time, since macOS ends a program whose file is overwritten.
rm -f bin/*
cp .work/dev/app/monitor bin/
# 1024 MiB allow four times the usual number of steps, see follow.lyr and nits.lyr. They use
# about 4.
"$lyr" build --dialect full --memory 1024 app/nits.lyr --out bin/dispsync-nits
cp native/nits.sh bin/nits
"$lyr" build --dialect full --memory 1024 app/follow.lyr --out bin/dispsync-follow
cp .work/dev/app/line bin/dispsync-line
cp native/follow.sh bin/follow
cc -O2 -Wall native/headroom.c -o bin/dispsync-headroom -framework CoreGraphics -framework CoreDisplay
cc -O2 -Wall native/ddc.c -o bin/dispsync-ddc -framework CoreFoundation -framework IOKit
