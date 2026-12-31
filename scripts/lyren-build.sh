#!/bin/bash
# Builds nits and its helper into this folder. Usage: ./build.sh PATH_TO_LYR
set -eu
cd "$(dirname "$0")"
"$1" check --dialect full never_falls.lyr
"$1" build --dialect full nits.lyr --out nits
cc -O2 -Wall headroom.c -o dispsync-headroom -framework CoreGraphics -framework CoreDisplay
