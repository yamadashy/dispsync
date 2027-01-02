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

# The values for other maximums, and by percentage. Each is calculated once more in fractions. Lyren has to be right, and
# Swift may only be one lower, where that lies exactly between two values.
compare_values() {
  swiftc -parse-as-library $core/{Mapping,Calibration}.swift lyren/tests/reference_nits.swift -o "$dir/reference_values"
  (cd lyren && "$lyr" build --dialect full tests/values.lyr --out "$dir/values") > /dev/null
  "$dir/reference_values" value-rows > "$dir/value-rows"
  "$dir/reference_values" values < "$dir/value-rows" > "$dir/values.swift"
  "$dir/values" "$dir/value-rows" > "$dir/values.lyren"
  paste -d ' ' "$dir/value-rows" "$dir/values.swift" "$dir/values.lyren" | python3 -c '
import sys
from fractions import Fraction
rows = lower = bad = 0
for row in sys.stdin:
    kind, level, headroom, bright, dark, *values = row.split()
    bright, dark = Fraction(bright), Fraction(dark)
    at = Fraction(int(level), 2**31) if kind == "slider" else Fraction(int(level) * 2**23, 400 * 65536 * int(headroom))
    percent = min(max(dark + at * (100 + bright - dark), 0), 100)
    for most, swift, lyren in zip([1, 80, 100, 255, 600, 65535], map(int, values[:6]), map(int, values[6:])):
        raised = percent * most / 100 + Fraction(1, 2)
        is_lower = swift == lyren - 1 and raised.denominator == 1
        lower += is_lower
        if lyren != raised // 1 or not (swift == lyren or is_lower):
            bad += 1
            if bad <= 20: print("value:", most, row, end="")
    rows += len(values) == 12
print(f"{rows} rows (light or slider) for 6 maximums: {bad} values are wrong, {lower} are between two and one lower in Swift")
if bad or rows != 65410: sys.exit("FAIL")'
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

# The same stories through SyncEngine.swift and policy.lyr. Without its margin, which Swift does
# not have, policy.lyr has to send the same at the same time, but for what is known.
compare_sync() {
  swiftc -parse-as-library $core/*.swift lyren/tests/reference_sync.swift -o "$dir/reference_sync"
  (cd lyren && "$lyr" build --dialect full tests/scenarios.lyr --out "$dir/scenarios") > /dev/null
  "$dir/reference_sync" < lyren/tests/scenarios.txt > "$dir/sync.swift"
  "$dir/scenarios" lyren/tests/scenarios.txt exact > "$dir/sync.exact"
  "$dir/scenarios" lyren/tests/scenarios.txt > "$dir/sync.lyren"
  diff "$dir/sync.swift" "$dir/sync.exact" | grep '^[<>]' > "$dir/sync.diff" || true
  if ! diff lyren/tests/scenarios_known.txt "$dir/sync.diff"; then echo "FAIL these are not the known differences"; return 1; fi
  # The margin may only change what happens on the way.
  for who in exact lyren; do sed -n '/^=/p; s/.* ends at/ends at/p' "$dir/sync.$who" > "$dir/ends.$who"; done
  if ! diff "$dir/ends.exact" "$dir/ends.lyren"; then echo "FAIL the margin changes how it ends"; return 1; fi
  # An hour at each brightness with readings that go back and forth by one nit.
  for nits in $(seq 1 420); do printf '= %s\n3 nits %s\n10 wavers 1\n3610 end -\n' $nits $nits; done > "$dir/hours"
  "$dir/scenarios" "$dir/hours" | awk '/^=/ { n = 0 } / sets / && ++n > 2 { print "it goes back and forth:", $0; bad = 1 }
    / ends / { ends++ } END { exit bad || ends != 420 }' || { echo "FAIL the readings of an hour"; return 1; }
  echo "ok: $(grep -c '^=' "$dir/sync.swift") stories, $(grep -c '^<' "$dir/sync.diff") lines differ (known)." \
    "$(grep -c ' sets ' "$dir/sync.exact") values sent without the margin, $(grep -c ' sets ' "$dir/sync.lyren") with it"
}

# Made-up days through SyncEngine.swift and the engine in Lyren, see stories.swift.
compare_engine() {
  swiftc -O -parse-as-library $core/*.swift lyren/tests/stories.swift -o "$dir/stories"
  (cd lyren && "$lyr" build --dialect full tests/sync_story.lyr --out "$dir/sync_story") > /dev/null
  "$dir/stories" "$dir/sync_story" 400 || { echo "FAIL the engines differ"; return 1; }
}

(compare_nits) > "$dir/nits.log" 2>&1 & nits=$!
(compare_values) > "$dir/values.log" 2>&1 & values=$!
(compare_ddc) > "$dir/ddc.log" 2>&1 & ddc=$!
(compare_sync) > "$dir/sync.log" 2>&1 & sync=$!
(compare_engine) > "$dir/engine.log" 2>&1 & engine=$!
failed=0
wait $nits || failed=1
wait $values || failed=1
wait $ddc || failed=1
wait $sync || failed=1
wait $engine || failed=1
cat "$dir/nits.log" "$dir/values.log" "$dir/ddc.log" "$dir/sync.log" "$dir/engine.log"
exit $failed
