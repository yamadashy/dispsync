#!/bin/bash
# Compares the Lyren version with the Swift one. Only reads; needs Xcode's tools.
# Usage: ./compare.sh PATH_TO_LYR          fixed inputs, through the functions of both
#        ./compare.sh PATH_TO_LYR live [N] N readings (5) of the real display, by both commands
set -euo pipefail
cd "$(dirname "$0")"
./build.sh "$1" > /dev/null
export PATH="$PWD:$PATH"

if [ "${2-}" = live ]; then
  swift build --package-path .. -c release --product dispsync > /dev/null
  for i in $(seq "${3:-5}"); do
    # Swift before and after, since the brightness may move in between.
    for who in swift lyren swift; do
      if [ $who = lyren ]; then echo "lyren  $(./nits once)"; else
        echo "swift  $(../.build/release/dispsync status 2>&1 |
          awk '/SDR white|headroom|target/ { sub(/^ */, ""); gsub(/  +/, " "); printf "%s; ", $0; n++ } !n { print }')"
      fi
    done
    sleep 1
  done
  exit
fi

mkdir -p .work
swiftc -parse-as-library ../Sources/NitsCore/{Mapping,Calibration}.swift reference.swift -o .work/reference
.work/reference rows > .work/rows
.work/reference answers < .work/rows > .work/swift
# The rows go in as one argument, so in parts that the system takes.
rm -f .work/part.*
split -l 2000 .work/rows .work/part.
for part in .work/part.*; do ./nits table "$(cat "$part")"; done |
  awk '{ if (NF != 2) print; else printf "%d %d.%d\n", $1, int($2 / 10), $2 % 10 }' > .work/lyren
paste -d ' ' .work/rows .work/swift .work/lyren | awk '
  $5 != $7 { value++; if (value <= 20) print "monitor value:", $0 }
  $6 != $8 { nits++; if (nits <= 5) print "shown nits:", $0 }
  END { print NR " rows (level headroom bright dark, swift value nits, lyren value nits)"
        print value + 0 " differ in the monitor value, " nits + 0 " in the shown nits" }'
