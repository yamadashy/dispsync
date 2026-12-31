#!/bin/bash
# Compares the DDC/CI code of the Lyren version with the Swift one. Needs Xcode's tools.
# Usage: ./compare_monitor.sh PATH_TO_LYR          the bytes, without a monitor
#        ./compare_monitor.sh PATH_TO_LYR live [N] N readings (3) of the real monitor, by both
#                                                  commands. Asks it for its brightness only.
set -euo pipefail
cd "$(dirname "$0")"
./build_monitor.sh "$1" > /dev/null
export PATH="$PWD:$PATH"

if [ "${2-}" = live ]; then
  swift build --package-path .. -c release --product dispsync > /dev/null
  for i in $(seq "${3:-3}"); do
    # Swift before and after, since the app may move the monitor in between.
    for who in swift lyren swift; do
      if [ $who = lyren ]; then echo "lyren  $(./monitor 2>&1 || true)"; else
        # Its errors have none of these lines and are shown whole.
        said=$(../.build/release/dispsync status 2>&1 || true)
        echo "swift  $(grep -E 'name:|brightness now:|headroom' <<< "$said" | sed 's/^ *//; s/  */ /g' | paste -sd ';' - || echo "$said")"
      fi
      sleep 1
    done
  done
  exit
fi

mkdir -p .work
swiftc -parse-as-library ../Sources/NitsCore/DDCPacket.swift reference_ddc.swift -o .work/reference_ddc
different=0
for what in request reply; do
  many=${what/%y/ie}s
  .work/reference_ddc $what-rows > .work/rows
  .work/reference_ddc $many < .work/rows > .work/swift
  # The rows go in as one argument, so in parts that the system takes.
  rm -f .work/part.*
  split -l 5000 .work/rows .work/part.
  # Each part of the requests starts with the request that reads.
  for part in .work/part.*; do ./monitor $many "$(cat "$part")"; done > .work/lyren
  if [ $what = request ]; then
    (head -1 .work/lyren; awk '$1 != "820110ac"' .work/lyren) > .work/lyren2
  else
    sed 's/^invalid: .*/invalid/' .work/lyren > .work/lyren2
  fi
  if diff .work/swift .work/lyren2 > .work/diff; then
    echo "ok: $(wc -l < .work/swift | tr -d ' ') lines of $many are the same"
  else
    head -20 .work/diff; echo "FAIL $many differ"; different=1
  fi
done
exit $different
