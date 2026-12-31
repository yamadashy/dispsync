#!/bin/bash
# Tests follow as a whole, with stand-ins for ioreg, pgrep and the helpers in C, so the real
# ones are not on its PATH. Their monitor is a file with the brightness. Each run has its own
# folder, and they run side by side. scripts/lyren-build.sh has to run first.
# Usage: tests/follow.sh PATH_TO_LYR [NAME...]   with names only these runs, with their output
set -euo pipefail
lyr=$(realpath "$1")
shift
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

mkdir "$dir/bin"
cp bin/follow bin/dispsync-follow bin/dispsync-line bin/monitor "$dir/bin"
# The level of the built-in display is in "nits". If that has two words, it changes between
# them with every look. "monitors" has a port and a name in each line.
cat > "$dir/bin/ioreg" <<'STUB'
#!/bin/bash
[ "$*" = "-w 2000 -rc IOMobileFramebufferShim" ] || exit 9
echo look >> looks
read -r one two < nits
[ -z "$two" ] || [ $(($(wc -l < looks) % 2)) = 0 ] || one=$two
printf '+-o Shim\n  |   "IONameMatched" = "disp0,t"\n  |   "IOMFBBrightnessLevel" = %s\n' $((one * 65536))
while read -r port name; do
  printf '+-o Shim\n  |   "IONameMatched" = "%s,t"\n  |   "DisplayAttributes" = {"ProductAttributes"={"ProductName"="%s","ProductID"=1}}\n' "$port" "$name"
done < monitors
STUB
printf '#!/bin/bash\necho 8388608\n' > "$dir/bin/dispsync-headroom"
printf '#!/bin/bash\n[ "$*" = "-x dispsync" ] || exit 9\nexit $(cat pgrep)\n' > "$dir/bin/pgrep"
# "faults" has a word for each request that sets, in order: ok, fail (the transfer fails),
# half (the same, but the value arrives) or ignore.
cat > "$dir/bin/dispsync-ddc" <<'STUB'
#!/bin/bash
echo "$*" >> asked
grep -q "^$1 " monitors || exit 3
[ -f answers ] || exit 1
max=$(cat max)
if [ "$2" = 820110ac ]; then
  [ ! -f locked ] || chmod 500 tmp/*
  now=$(cat now)
  printf '6e8802001000%04x%04x%02x00\n' $max $now $((0x50 ^ 0x6E ^ 0x88 ^ 2 ^ 0x10 ^ (max >> 8) ^ (max & 255) ^ now))
  exit
fi
[ "$#" = 3 ] && [ "$3" = "$(printf %04x $max)" ] || exit 2
echo $((16#${2:6:4})) >> sets
case $(sed -n "$(wc -l < sets | tr -d ' ')p" faults) in
  fail) exit 1 ;;
  half) tail -1 sets > now; exit 1 ;;
  ignore) ;;
  *) tail -1 sets > now ;;
esac
STUB
chmod +x "$dir/bin"/*

# The same program, but it hands over to the next process after a few looks.
mkdir "$dir/short"
cp -R app .config.lyr "$dir/short"
sed -i '' 's/^let enough : u32 := 1000$/let enough : u32 := 6/; s/^let too_many : u32 := 4000$/let too_many : u32 := 12/' "$dir/short/app/follow.lyr"
[ "$(diff app/follow.lyr "$dir/short/app/follow.lyr" | grep -c '^>')" = 2 ] || { echo "FAIL the limits are not changed"; exit 1; }
(cd "$dir/short" && "$lyr" build --dialect full app/follow.lyr --out short) > "$dir/short/log" 2>&1 || { cat "$dir/short/log"; exit 1; }

# Starts follow in its own process group, as in a terminal, so that INT reaches all of it
# like Ctrl-C.
start() {
  perl -e 'setpgrp; $SIG{$_} = "DEFAULT" for qw(INT TERM HUP QUIT PIPE); exec @ARGV' follow "$@" > out 2>&1 &
  follow=$!
}
fail() { echo "FAIL $name: $*"; echo "  sets: $(paste -sd ' ' sets), now $(cat now)"; sed 's/^/  /' out; exit 1; }
# until COMMAND...: waits until it is true.
until_() { for _ in $(seq 300); do ! "$@" || return 0; sleep 0.05; done; fail "waited for: $*"; }
said() { grep -q -- "$1" out; }
shows() { [ "$(cat now)" = "$1" ]; }
gone() { ! kill -0 "$1" 2> /dev/null; }
# ends STATUS SETS NOW: how it has to end, and what has to be sent by then.
ends() {
  local status=0
  for _ in $(seq 300); do ! gone $follow || break; sleep 0.05; done
  gone $follow || { kill -9 -$follow; fail "it does not end"; }
  { wait $follow; } 2> /dev/null || status=$?
  [ $status = "$1" ] || fail "status $status and not $1"
  [ "$(paste -sd ' ' sets)" = "$2" ] || fail "it should send $2"
  shows "$3" || fail "it should end at $3"
  [ -z "$(ls tmp)" ] || fail "it leaves files behind"
}
looked() { local n; n=$(wc -l < looks); until_ more_looks $((n + $1)); }
more_looks() { [ "$(wc -l < looks)" -ge "$1" ]; }
only_read() { ! grep -qvE '^dispext[0-9]+ 820110ac$' asked; }

follows_and_puts_back() { start; until_ shows 50; echo 100 > nits; until_ shows 25; kill -INT -- -$follow; ends 0 "50 25 89" 89; said "DELL U2723QX is back at 89" || fail; }
stops_on_TERM() { start; until_ shows 50; kill -TERM $follow; ends 0 "50 89" 89; }
stops_on_HUP() { start; until_ shows 50; kill -HUP -- -$follow; ends 0 "50 89" 89; }
stops_on_QUIT() { start; until_ shows 50; kill -QUIT -- -$follow; ends 0 "50 89" 89; }
stops_on_many() { start; until_ shows 50; for s in INT INT TERM HUP INT; do kill -$s -- -$follow; sleep 0.02; done; ends 0 "50 89" 89; }
stops_at_once() { start; kill -INT -- -$follow 2> /dev/null || sleep 0.2; kill -INT -- -$follow 2> /dev/null || true; for _ in $(seq 300); do ! gone $follow || break; sleep 0.05; done; shows 89 || fail; }
program_is_killed() { start; until_ shows 50; pkill -9 -P $follow -x dispsync-follow; ends 1 "50 89" 89; said "ended with status 137" || fail; }
script_is_killed() { start; until_ shows 50; kill -9 $follow; until_ shows 89; until_ gone_program; [ "$(paste -sd ' ' sets)" = "50 89" ] || fail; }
gone_program() { ! /usr/bin/pgrep -g $follow . > /dev/null; }
nobody_reads() {
  perl -e 'setpgrp; exec @ARGV' bash -c 'follow 2>&1 | sed "/ set /q"' > out & follow=$!
  until_ shows 50; echo 100 > nits; until_ shows 89; until_ gone_program; [ "$(tail -1 sets)" = 89 ] || fail; [ -z "$(ls tmp)" ] || fail
}
nobody_reads_and_it_is_stopped() {
  perl -e 'setpgrp; $SIG{INT} = "DEFAULT"; exec @ARGV' bash -c 'follow 2>&1 | sed "/ set /q"' > out & follow=$!
  until_ shows 50; kill -INT -- -$follow; until_ shows 89; until_ gone_program
}
app_runs() { echo 0 > pgrep; start; ends 1 "" 89; said "Dispsync is running" || fail; [ ! -s asked ] || fail "it asked"; }
pgrep_fails() { echo 3 > pgrep; start; ends 1 "" 89; said "pgrep failed" || fail; [ ! -s asked ] || fail "it asked"; }
dry_run() {
  echo 0 > pgrep; start --dry-run --verbose; until_ said "from 89 to 50 of 100. Nothing was sent"; echo 100 > nits
  until_ said "from 89 to 25 of 100"; kill -INT -- -$follow; ends 0 "" 89; only_read || fail "it sent something"
  [ "$(grep -c would out)" = 2 ] || fail
}
wavering() { echo "209 210" > nits; start; until_ said "to 5"; looked 25; kill -INT -- -$follow; ends 0 "$(head -1 sets) 89" 89; }
no_change() { echo 50 > now; start; looked 8; kill -INT -- -$follow; ends 0 "" 50; said "Nothing was changed" || fail; }
failed_send() { echo "fail" > faults; start; until_ shows 50; kill -INT -- -$follow; ends 0 "50 50 89" 89; }
half_a_send() { echo "half" > faults; start; until_ said "answers again"; kill -INT -- -$follow; ends 0 "50 89" 89; }
ignored_send() { echo "ignore" > faults; start; until_ said "does not take"; until_ shows 50; kill -INT -- -$follow; ends 0 "50 50 89" 89; }
failed_restore() { printf 'ok\nfail\nfail\n' > faults; start; until_ shows 50; kill -INT -- -$follow; ends 0 "50 89 89 89" 89; }
restore_by_script() { printf 'ok\nfail\nfail\nfail\n' > faults; start; until_ shows 50; kill -INT -- -$follow; ends 1 "50 89 89 89 89" 89; }
no_way_back() { start; until_ shows 50; /bin/rm answers; kill -INT -- -$follow; ends 1 50 50; said "Set it by hand: monitor set 89 'DELL U2723QX'" || fail; }
silent_monitor() { /bin/rm answers; start; until_ said "no usable answer"; kill -INT -- -$follow; ends 0 "" 89; }
silent_for_a_while() { start; until_ shows 50; /bin/rm answers; echo 100 > nits; until_ said "was not sent\|no usable answer"; : > answers; until_ shows 25; kill -INT -- -$follow; ends 0 "50 25 89" 89; }
unplugged() { start; until_ shows 50; : > monitors; echo 100 > nits; until_ said "no external monitor"; echo "dispext1 DELL U2723QX" > monitors; until_ shows 25; grep -q '^dispext1 8403' asked || fail; kill -INT -- -$follow; ends 0 "50 25 89" 89; }
another_monitor() { start; until_ shows 50; echo "dispext0 LG HDR 4K" > monitors; echo 100 > nits; until_ said "no external monitor matches"; looked 6; shows 50 || fail; echo "dispext0 DELL U2723QX" > monitors; until_ shows 25; kill -INT -- -$follow; ends 0 "50 25 89" 89; }
two_monitors() { echo "dispext1 LG HDR 4K" >> monitors; start; until_ said "more than one"; kill -INT -- -$follow; ends 0 "" 89; [ ! -s asked ] || fail "it asked"; }
the_second() { echo "dispext1 LG HDR 4K" >> monitors; start lg; until_ shows 50; kill -INT -- -$follow; ends 0 "50 89" 89; ! grep -q dispext0 asked || fail; }
lid() { start; until_ shows 50; echo 0 > nits; until_ said "is off"; looked 3; echo 100 > nits; until_ shows 25; [ "$(grep -c "is off" out)" = 1 ] || fail "it says it again"; kill -INT -- -$follow; ends 0 "50 25 89" 89; }
adjustments() { start -28.88 11.59; until_ shows 41; kill -INT -- -$follow; ends 0 "41 89" 89; }
adjustments_and_name() { start -28.88 11.59 dell; until_ shows 41; kill -INT -- -$follow; ends 0 "41 89" 89; }
maximum() { echo 255 > max; start; until_ shows 128; echo 500 > nits; until_ shows 255; kill -INT -- -$follow; ends 0 "128 255 89" 89; }
conflict() {
  start; until_ shows 50; echo 20 > now; until_ said "from 20 to 50"; until_ shows 50; sleep 1; echo 20 > now
  ends 1 "50 50" 20; said "something else keeps changing DELL U2723QX" || fail
}
unsaved() { : > locked; start; until_ gone $follow; chmod 700 tmp/*; /bin/rm -rf tmp/*; ends 1 "" 89; said "could not be saved" || fail; }
no_helper() { /bin/rm -f bin/dispsync-headroom; start; until_ said "dispsync-headroom"; kill -INT -- -$follow; ends 0 "" 89; }
short() { /bin/cp -f "$dir/short/short" bin/dispsync-follow; }
other_process() { until_ new_process "$(program)"; }
program() { pgrep_ -P $follow -x dispsync-follow || true; }
pgrep_() { /usr/bin/pgrep "$@"; }
new_process() { local p; p=$(program); [ -n "$p" ] && [ "$p" != "$1" ]; }
hands_over() {
  short; start; until_ shows 50; other_process; other_process; echo 100 > nits; until_ shows 25; other_process; looked 4
  kill -INT -- -$follow; ends 0 "50 25 89" 89; [ "$(grep -c "at the start" out)" = 1 ] || fail "it says twice how it starts"
}
hands_over_unchanged() { short; echo 50 > now; start; looked 20; kill -INT -- -$follow; ends 0 "" 50; }
hands_over_while_it_fails() { short; start; until_ shows 50; /bin/rm answers; echo 100 > nits; looked 30; : > answers; until_ shows 25; kill -INT -- -$follow; ends 0 "50 25 89" 89; }
hands_over_often_stopped() { short; start; until_ shows 50; other_process; for _ in 1 2 3; do kill -INT -- -$follow; done; ends 0 "50 89" 89; }
app_starts_later() { short; start; until_ shows 50; echo 0 > pgrep; ends 1 50 50; said "left to it" || fail; }
wrong_words() {
  start 1 x; ends 2 "" 89; said "DARK has no digit" || fail
  start 1 2 3 4; ends 2 "" 89; said "too many arguments" || fail
  start 1e300 2; ends 2 "" 89; said "BRIGHT is too large" || fail
  [ ! -s looks ] || fail "it looked"
}

run() {
  name=$1
  mkdir "$dir/$name" && cd "$dir/$name"
  mkdir tmp; cp -R "$dir/bin" .
  : > asked; : > sets; : > looks; : > faults; : > answers; : > out
  echo 100 > max; echo 89 > now; echo 200 > nits; echo 1 > pgrep; echo "dispext0 DELL U2723QX" > monitors
  export TMPDIR="$PWD/tmp" PATH="$PWD/bin:$PATH"
  $name
  : > passed
}
all="follows_and_puts_back stops_on_TERM stops_on_HUP stops_on_QUIT stops_on_many stops_at_once
  program_is_killed script_is_killed nobody_reads nobody_reads_and_it_is_stopped app_runs pgrep_fails
  dry_run wavering no_change failed_send half_a_send ignored_send failed_restore restore_by_script
  no_way_back silent_monitor silent_for_a_while unplugged another_monitor two_monitors the_second lid
  adjustments adjustments_and_name maximum conflict unsaved no_helper wrong_words
  hands_over hands_over_unchanged hands_over_while_it_fails hands_over_often_stopped app_starts_later"
runs=0
for name in ${*:-$all}; do (run "$name") & runs=$((runs + 1)); done
wait
for name in ${*:-$all}; do
  [ $# = 0 ] || { echo "$name:"; sed 's/^/  /' "$dir/$name/out"; }
  [ -f "$dir/$name/passed" ] || failed=yes
done
[ -z "${failed-}" ] || exit 1
echo "$runs runs of follow"
