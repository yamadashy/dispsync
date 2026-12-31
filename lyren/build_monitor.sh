#!/bin/bash
# Builds monitor and its helper into this folder. Usage: ./build_monitor.sh PATH_TO_LYR
set -eu
cd "$(dirname "$0")"
"$1" build --dialect full monitor.lyr --out monitor
cc -O2 -Wall ddc.c -o dispsync-ddc -framework CoreFoundation -framework IOKit
