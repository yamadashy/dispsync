#!/bin/bash
# Tests scripts/lyren-try-follow.sh in folders with stand-ins only, for ioreg, pgrep, the two
# helpers and the build, so the real ones are not on its PATH. Their monitor is a file
# with the brightness. scripts/lyren-build.sh has to run first.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

bin=$dir/trial/lyren/bin
mkdir -p "$bin" "$dir/trial/scripts" "$dir/trial/tmp"
cp scripts/lyren-try-follow.sh "$dir/trial/scripts"
cp lyren/bin/{follow,dispsync-follow,monitor} "$bin"
printf '#!/bin/bash\n' > "$dir/trial/scripts/lyren-build.sh"
cat > "$bin/ioreg" <<'STUB'
#!/bin/bash
cd "$(dirname "$0")"
printf '+-o Shim\n  |   "IONameMatched" = "disp0,t"\n  |   "IOMFBBrightnessLevel" = %s\n' $(($(cat nits) * 65536))
printf '+-o Shim\n  |   "IONameMatched" = "dispext0,t"\n  |   "DisplayAttributes" = {"ProductAttributes"={"ProductName"="%s","ProductID"=1}}\n' "$(cat product)"
STUB
printf '#!/bin/bash\necho 8388608\n' > "$bin/dispsync-headroom"
printf '#!/bin/bash\n[ "$*" = "-x dispsync" ] || exit 9\nexit $(cat "$(dirname "$0")/app")\n' > "$bin/pgrep"
# While there is a file "broken", nothing arrives.
cat > "$bin/dispsync-ddc" <<'STUB'
#!/bin/bash
cd "$(dirname "$0")"
echo "$*" >> asked
if [ "$2" = 820110ac ]; then
  now=$(cat now)
  printf '6e8802001000%04x%04x%02x00\n' 100 "$now" $((0x50 ^ 0x6E ^ 0x88 ^ 2 ^ 0x10 ^ 100 ^ now))
  exit
fi
[ "$#" = 3 ] && [ "$3" = 0064 ] || exit 2
echo "$((16#${2:6:4}))" >> sets
[ ! -f broken ] || exit 1
# In one step, so that nobody reads half of it.
tail -1 sets > now.new; mv now.new now
STUB
chmod +x "$bin"/* "$dir/trial/scripts"/*
echo 89 > "$bin/now"; echo 200 > "$bin/nits"; echo 1 > "$bin/app"; echo "DELL U2723QX" > "$bin/product"
: > "$bin/sets"; : > "$bin/asked"

fail() { echo "FAIL $title: $*"; echo "  sets: $(paste -sd ' ' "$at/sets"), now $(cat "$at/now")"; sed 's/^/  /' "$at/out"; exit 1; }
# until COMMAND...: waits until it is true. Two minutes only end a trial that would never do so.
until_() { local end=$((SECONDS + 120)); while ! "$@"; do [ $SECONDS -lt $end ] || fail "waited for: $*"; sleep 0.05; done; }
shows() { [ "$(cat "$at/now")" = "$1" ]; }
# dispsync-follow has a group of its own. Its first argument is a file in this folder.
program() { /usr/bin/pgrep -f "^dispsync-follow $root/"; }
all_gone() { ! /usr/bin/pgrep -g $trial . > /dev/null && ! program > /dev/null; }
no_program() { ! program > /dev/null; }
interrupt() { kill -${1:-INT} -- -$trial 2> /dev/null || true; }
put() { echo "$1" > "$at/$2.put"; mv "$at/$2.put" "$at/$2"; }
# In its own process group, as in a terminal, so that INT reaches all of it like Ctrl-C.
start() {
  TMPDIR=$root/tmp PATH="$at:$PATH" perl -e 'setpgrp; $SIG{$_} = "DEFAULT" for qw(INT TERM HUP PIPE); exec @ARGV' \
    "$root/scripts/lyren-try-follow.sh" lyr "$@" > "$at/out" 2>&1 &
  trial=$!
  until_ has_group
}
has_group() { kill -0 -- -$trial 2> /dev/null || ! kill -0 $trial 2> /dev/null; }
# ends STATUS SETS NOW LAST_LINE
ends() {
  local status=0
  until_ all_gone
  { wait $trial; } 2> /dev/null || status=$?
  [ $status = "$1" ] || fail "status $status and not $1"
  [ "$(paste -sd ' ' "$at/sets")" = "$2" ] || fail "it should send $2"
  [ "$(cat "$at/now")" = "$3" ] || fail "it should end at $3"
  [[ $(tail -1 "$at/out") = $4 ]] || fail "it should end with: $4"
  [ -z "$(ls -d "$root"/tmp/follow.* 2> /dev/null)" ] || fail "follow leaves files behind"
}
back="DELL U2723QX: brightness 89 of 100. The old brightness is back."
# 15 s are only so long that a slow Mac follows twice before the end.
well() { start 15; until_ shows 50; put 100 nits; until_ shows 25; ends 0 "50 25 89" 89 "ok: 2 changes in 15 s. The log is *"; grep -q "built-in 100.0 nits" "$root"/tmp/lyren-try-follow.* || fail "no log"; }
ctrl_c() { start; until_ shows 50; interrupt; ends 130 "50 89" 89 "$back"; }
ctrl_c_often() { start; until_ shows 50; for _ in 1 2 3 4; do interrupt; done; ends 130 "50 89" 89 "$back"; }
stopped_at_once() { start; interrupt; until_ all_gone; shows 89 || fail "not back"; }
stopped_as_it_starts() { start; until_ grep -q "By hand" "$at/out"; interrupt; until_ all_gone; shows 89 || fail "not back"; [ -z "$(ls -d "$root"/tmp/follow.* 2> /dev/null)" ] || fail "follow leaves files behind"; }
terminated() { start; until_ shows 50; kill -TERM $trial; ends 143 "50 89" 89 "$back"; }
closed() { start; until_ shows 50; interrupt HUP; ends 129 "50 89" 89 "$back"; }
program_dies() { start; until_ shows 50; kill -9 "$(program)"; ends 1 "50 89" 89 "$back"; }
script_dies() { start; until_ shows 50; kill -9 "$(/usr/bin/pgrep -g $trial -f 'bin/follow --verbose' | head -1)"; until_ shows 89; until_ no_program; /bin/rm -rf "$root"/tmp/follow.*; { wait $trial; } 2> /dev/null && fail "status 0"; [ "$(cat "$at/now")" = 89 ] || fail "not back"; }
no_way_back() { start; until_ shows 50; : > "$at/broken"; interrupt; { wait $trial; } 2> /dev/null || true; [[ $(tail -1 "$at/out") = FAIL*"Set it by hand: "*"monitor put-back 89 'DELL U2723QX'" ]] || fail "no command"; [ "$(tail -1 "$at/sets")" = 89 ] || fail; }
app_runs() { put 0 app; start; ends 1 "" 89 "Dispsync is running*"; [ ! -s "$at/asked" ] || fail "it asked"; }
pgrep_fails() { put 3 app; start; ends 1 "" 89 "pgrep failed*"; [ ! -s "$at/asked" ] || fail "it asked"; }
another_monitor() { put "LG HDR 4K" product; start; ends 1 "" 89 'monitor: no external monitor matches "dell"*'; }
nobody_reads() {
  TMPDIR=$root/tmp PATH="$at:$PATH" "$root/scripts/lyren-try-follow.sh" lyr 15 2>&1 | sed '/ set /q' > "$at/out" || true
  until_ shows 89
  [ -s "$at/sets" ] || fail "it never followed"
}

titles="well ctrl_c ctrl_c_often stopped_at_once stopped_as_it_starts terminated closed program_dies script_dies no_way_back app_runs pgrep_fails another_monitor nobody_reads"
trials=0
for title in $titles; do
  trials=$((trials + 1))
  /bin/cp -R "$dir/trial" "$dir/$title"
  (root=$dir/$title at=$dir/$title/lyren/bin; $title; : > "$root/passed") &
done
wait
for title in $titles; do [ -f "$dir/$title/passed" ] || { echo "not passed: $title"; failed=yes; }; done
[ -z "${failed-}" ] || exit 1
echo "$trials trials"
