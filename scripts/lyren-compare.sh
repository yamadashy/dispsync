#!/bin/bash
# Compares the Lyren version with the Swift one. Only reads; needs Xcode's tools.
# Usage: scripts/lyren-compare.sh PATH_TO_LYR           fixed inputs, through the functions of both
#        scripts/lyren-compare.sh PATH_TO_LYR live [N]  N readings (3) of the real displays, by
#                                                       both commands
set -euo pipefail
[ $# -ge 1 ] || { echo "usage: scripts/lyren-compare.sh PATH_TO_LYR [live [N]]" >&2; exit 2; }
lyr=$(realpath "$1")
cd "$(dirname "$0")/.."
scripts/lyren-build.sh "$lyr" > /dev/null
export PATH="$PWD/lyren/bin:$PATH"

if [ "${2-}" = live ]; then
  swift build --package-path swift -c release --product dispsync > /dev/null
  for i in $(seq "${3:-3}"); do
    # Swift before and after, since the brightness may move in between.
    for who in swift lyren swift; do
      if [ $who = lyren ]; then echo "lyren  $(nits once); $(monitor 2>&1 || true)"; else
        # Its errors have none of these lines and are shown whole.
        said=$(swift/.build/release/dispsync status 2>&1 || true)
        echo "swift  $(grep -E 'name:|brightness now:|SDR white|headroom|target' <<< "$said" | sed 's/^ *//; s/  */ /g' | paste -sd ';' - || echo "$said")"
      fi
      sleep 1
    done
  done
  exit
fi

dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT
core=swift/Sources/NitsCore

# The rows go in as one argument, so in parts that the system takes.
# in_parts COMMAND LINES FILE
in_parts() { split -l "$2" "$3" "$3.part."; for part in "$3".part.*; do $1 "$(cat "$part")"; done; }

# These differences are known, see lyren/README.md. Any other number needs a look.
compare_nits() {
  swiftc -parse-as-library $core/{Mapping,Calibration}.swift lyren/tests/reference_nits.swift -o "$dir/reference_nits"
  "$dir/reference_nits" rows > "$dir/nits"
  "$dir/reference_nits" answers < "$dir/nits" > "$dir/nits.swift"
  in_parts "nits table" 2000 "$dir/nits" |
    awk '{ if (NF != 2) print; else printf "%d %d.%d\n", $1, int($2 / 10), $2 % 10 }' > "$dir/nits.lyren"
  paste -d ' ' "$dir/nits" "$dir/nits.swift" "$dir/nits.lyren" | awk '
    $5 != $7 { value++; if (value <= 20) print "monitor value:", $0 }
    $6 != $8 { nits++; if (nits <= 5) print "shown nits:", $0 }
    END { print NR " rows (level headroom bright dark, swift value nits, lyren value nits)"
          print value + 0 " differ in the monitor value (181 known), " nits + 0 " in the shown nits (500 known)"
          if (NR != 83227 || value != 181 || nits != 500) { print "FAIL that is not what is known"; exit 1 } }'
}

compare_ddc() {
  swiftc -parse-as-library $core/DDCPacket.swift lyren/tests/reference_ddc.swift -o "$dir/reference_ddc"
  different=0
  for what in request reply; do
    many=${what/%y/ie}s
    "$dir/reference_ddc" $what-rows > "$dir/$what"
    "$dir/reference_ddc" $many < "$dir/$what" > "$dir/$what.swift"
    # Each part of the requests starts with the request that reads.
    in_parts "monitor $many" 5000 "$dir/$what" > "$dir/$what.all"
    if [ $what = request ]; then
      (head -1 "$dir/$what.all"; awk '$1 != "820110ac"' "$dir/$what.all") > "$dir/$what.lyren"
    else
      sed 's/^invalid: .*/invalid/' "$dir/$what.all" > "$dir/$what.lyren"
    fi
    if diff "$dir/$what.swift" "$dir/$what.lyren" > "$dir/$what.diff"; then
      echo "ok: $(wc -l < "$dir/$what.swift" | tr -d ' ') lines of $many are the same"
    else
      head -20 "$dir/$what.diff"; echo "FAIL $many differ"; different=1
    fi
  done
  return $different
}

(compare_nits) > "$dir/nits.log" 2>&1 & nits=$!
(compare_ddc) > "$dir/ddc.log" 2>&1 & ddc=$!
failed=0
wait $nits || failed=1
wait $ddc || failed=1
cat "$dir/nits.log" "$dir/ddc.log"
exit $failed
