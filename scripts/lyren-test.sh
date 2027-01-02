#!/bin/bash
# Runs all tests of the Lyren version. They use stand-ins and need no display.
# Usage: scripts/lyren-test.sh PATH_TO_LYR
set -eu
[ $# = 1 ] || { echo "usage: scripts/lyren-test.sh PATH_TO_LYR" >&2; exit 2; }
lyr=$(realpath "$1")
cd "$(dirname "$0")/.."
logs=$(mktemp -d)
trap '/bin/rm -rf "$logs"' EXIT

scripts/check-fixtures.py
scripts/lyren-build.sh "$lyr"

cd lyren
names=(units refused follow sync nits monitor try_set try_follow)
"$lyr" test > "$logs/units" 2>&1 < /dev/null & jobs=($!)
tests/refused.sh "$lyr" > "$logs/refused" 2>&1 & jobs+=($!)
tests/follow.sh "$lyr" > "$logs/follow" 2>&1 & jobs+=($!)
tests/sync.sh "$lyr" > "$logs/sync" 2>&1 & jobs+=($!)
for name in nits monitor try_set try_follow; do tests/$name.sh > "$logs/$name" 2>&1 & jobs+=($!); done
failed=0
for i in "${!names[@]}"; do
  if wait "${jobs[$i]}"; then
    echo "ok ${names[$i]}: $(tail -1 "$logs/${names[$i]}")"
  else
    echo "FAIL ${names[$i]}"; cat "$logs/${names[$i]}"; failed=1
  fi
done
exit $failed
