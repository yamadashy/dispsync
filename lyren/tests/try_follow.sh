#!/bin/bash
# Tests scripts/lyren-try-follow.sh in folders with stand-ins only, for ioreg, pgrep, the
# helpers in C and the build, so the real ones are not on its PATH. Their monitor is a file
# with the brightness. scripts/lyren-build.sh has to run first.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

bin=$dir/trial/lyren/bin
mkdir -p "$bin" "$dir/trial/scripts" "$dir/trial/tmp"
cp scripts/lyren-try-follow.sh "$dir/trial/scripts"
cp lyren/bin/{follow,dispsync-follow,dispsync-line,monitor} "$bin"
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
tail -1 sets > now
STUB
chmod +x "$bin"/* "$dir/trial/scripts"/*
echo 89 > "$bin/now"; echo 200 > "$bin/nits"; echo 1 > "$bin/app"; echo "DELL U2723QX" > "$bin/product"
: > "$bin/sets"; : > "$bin/asked"

fail() { echo "FAIL $title: $*"; echo "  sets: $(paste -sd ' ' "$at/sets"), now $(cat "$at/now")"; sed 's/^/  /' "$at/out"; exit 1; }
wait_for() { for _ in $(seq 300); do [ "$(cat "$at/now")" != "$1" ] || return 0; sleep 0.05; done; fail "it never came to $1"; }
# In its own process group, as in a terminal, so that INT reaches all of it like Ctrl-C.
start() {
  TMPDIR=$root/tmp PATH="$at:$PATH" perl -e 'setpgrp; $SIG{$_} = "DEFAULT" for qw(INT TERM HUP PIPE); exec @ARGV' \
    "$root/scripts/lyren-try-follow.sh" lyr "$@" > "$at/out" 2>&1 &
  trial=$!
}
# ends STATUS SETS NOW LAST_LINE
ends() {
  local status=0
  { wait $trial; } 2> /dev/null || status=$?
  [ $status = "$1" ] || fail "status $status and not $1"
  [ "$(paste -sd ' ' "$at/sets")" = "$2" ] || fail "it should send $2"
  [ "$(cat "$at/now")" = "$3" ] || fail "it should end at $3"
  [[ $(tail -1 "$at/out") = $4 ]] || fail "it should end with: $4"
  [ -z "$(ls -d "$root"/tmp/follow.* 2> /dev/null)" ] || fail "follow leaves files behind"
  ! /usr/bin/pgrep -g $trial . > /dev/null || fail "something still runs"
}
back="DELL U2723QX: brightness 89 of 100. The old brightness is back."
well() { start 3; wait_for 50; echo 100 > "$at/nits"; wait_for 25; ends 0 "50 25 89" 89 "ok: 2 changes in 3 s. The log is *"; grep -q "built-in 100.0 nits" "$root"/tmp/lyren-try-follow.* || fail "no log"; }
ctrl_c() { start; wait_for 50; kill -INT -- -$trial; ends 130 "50 89" 89 "$back"; }
ctrl_c_often() { start; wait_for 50; for _ in 1 2 3 4; do kill -INT -- -$trial; sleep 0.05; done; ends 130 "50 89" 89 "$back"; }
terminated() { start; wait_for 50; kill -TERM $trial; ends 143 "50 89" 89 "$back"; }
closed() { start; wait_for 50; kill -HUP -- -$trial; ends 129 "50 89" 89 "$back"; }
program_dies() { start; wait_for 50; kill -9 "$(/usr/bin/pgrep -g $trial -x dispsync-follow)"; ends 1 "50 89" 89 "$back"; }
script_dies() { start; wait_for 50; kill -9 "$(/usr/bin/pgrep -g $trial -f 'bin/follow --verbose' | head -1)"; wait_for 89; for _ in $(seq 100); do ! /usr/bin/pgrep -g $trial -x dispsync-follow > /dev/null || sleep 0.05; done; /bin/rm -rf "$root"/tmp/follow.*; { wait $trial; } 2> /dev/null && fail "status 0"; [ "$(cat "$at/now")" = 89 ] || fail "not back"; }
no_way_back() { start; wait_for 50; : > "$at/broken"; kill -INT -- -$trial; { wait $trial; } 2> /dev/null || true; [[ $(tail -1 "$at/out") = FAIL*"Set it by hand: "*"monitor set 89 'DELL U2723QX'" ]] || fail "no command"; [ "$(tail -1 "$at/sets")" = 89 ] || fail; }
app_runs() { echo 0 > "$at/app"; start; ends 1 "" 89 "Dispsync is running*"; [ ! -s "$at/asked" ] || fail "it asked"; }
pgrep_fails() { echo 3 > "$at/app"; start; ends 1 "" 89 "pgrep failed*"; [ ! -s "$at/asked" ] || fail "it asked"; }
another_monitor() { echo "LG HDR 4K" > "$at/product"; start; ends 1 "" 89 'monitor: no external monitor matches "dell"*'; }
nobody_reads() {
  TMPDIR=$root/tmp PATH="$at:$PATH" "$root/scripts/lyren-try-follow.sh" lyr 3 2>&1 | sed '/ set /q' > "$at/out" || true
  for _ in $(seq 100); do [ "$(cat "$at/now")" != 89 ] || break; sleep 0.05; done
  [ "$(cat "$at/now")" = 89 ] && [ -s "$at/sets" ] || fail "not back"
}

titles="well ctrl_c ctrl_c_often terminated closed program_dies script_dies no_way_back app_runs pgrep_fails another_monitor nobody_reads"
trials=0
for title in $titles; do
  trials=$((trials + 1))
  /bin/cp -R "$dir/trial" "$dir/$title"
  (root=$dir/$title at=$dir/$title/lyren/bin; $title; : > "$root/passed") &
done
wait
for title in $titles; do [ -f "$dir/$title/passed" ] || failed=yes; done
[ -z "${failed-}" ] || exit 1
echo "$trials trials"
