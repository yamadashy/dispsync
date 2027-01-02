#!/bin/bash
# Tests follow as a whole, with stand-ins for ioreg, pgrep and the two helpers, so the real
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
cp bin/follow bin/dispsync-follow bin/monitor "$dir/bin"
# The level of the built-in display is in "nits". If that has two words, it changes between
# them with every look. "monitors" has a port and a name in each line. A look takes as long as
# there is a file "busy", and makes a file "waits" then.
cat > "$dir/bin/ioreg" <<'STUB'
#!/bin/bash
[ "$*" = "-w 2000 -rc IOMobileFramebufferShim" ] || exit 9
echo look >> looks
while [ -f busy ]; do : > waits; sleep 0.05; done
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
  # Something else sets its own value again and again.
  [ ! -f held ] || { cp held now.new; mv now.new now; }
  [ ! -f locked ] || chmod 500 tmp
  now=$(cat now)
  printf '6e8802001000%04x%04x%02x00\n' $max $now $((0x50 ^ 0x6E ^ 0x88 ^ 2 ^ 0x10 ^ (max >> 8) ^ (max & 255) ^ now))
  exit
fi
[ "$#" = 3 ] && [ "$3" = "$(printf %04x $max)" ] || exit 2
# In one step, so that nobody reads half of it.
arrives() { tail -1 sets > now.new; mv now.new now; }
echo $((16#${2:6:4})) >> sets
[ ! -f slow ] || sleep 0.5
case $(sed -n "$(wc -l < sets | tr -d ' ')p" faults) in
  fail) exit 1 ;;
  half) arrives; exit 1 ;;
  ignore) ;;
  *) arrives ;;
esac
STUB
chmod +x "$dir/bin"/*

# variant NAME FILE SED LINES: the same program with other limits, as LINES changed lines.
variant() {
  mkdir "$dir/$1"
  cp -R app .config.lyr "$dir/$1"
  sed -i '' "$3" "$dir/$1/app/$2"
  [ "$(diff "app/$2" "$dir/$1/app/$2" | grep -c '^>')" = "$4" ] || { echo "FAIL $1 does not change the limits"; exit 1; }
  (cd "$dir/$1" && "$lyr" build --dialect full app/follow.lyr --out program) > "$dir/$1/log" 2>&1 || { cat "$dir/$1/log"; exit 1; }
}
# It looks for the app again after a few looks.
variant wary follow.lyr 's/^let looks_between : u32 := 1000$/let looks_between : u32 := 5/' 1
# It never takes a break for sleep. 5 seconds without a look are possible on a busy Mac, and the
# monitor is then read again as if nothing had been sent. policy.lyr has the tests of sleep.
variant awake policy.lyr 's/^let asleep : u32 := 5000$/let asleep : u32 := 1000000/' 1
# It runs out of memory at the first look after a change.
variant greedy follow.lyr 's/^      | nobody -> went (rested d ms)$/      | nobody -> (eat "greedy" 64; went (rested d ms))/; s/^let rested :/let eat : string -> u32 -> () \/ alloc, fail oom := | _ 0 -> () | s n -> eat "${s}${s}" (n - 1)\
&/' 2
use() { /bin/cp -f "$dir/$1/program" bin/dispsync-follow; }

# Starts follow in its own process group, as in a terminal, so that INT reaches all of it
# like Ctrl-C. Before there is that group, no signal would reach anything.
start() {
  perl -e 'setpgrp; $SIG{$_} = "DEFAULT" for qw(INT TERM HUP QUIT PIPE); exec @ARGV' follow "$@" > out 2>&1 &
  follow=$!
  until_ has_group
}
# The same in a terminal, of which script has the other end. monitor does nothing here, so that
# follow.sh cannot put the brightness back, but only the program itself.
in_terminal() {
  printf '#!/bin/bash\n: > by_script\nexit 1\n' > bin/monitor
  perl -e '$SIG{$_} = "DEFAULT" for qw(INT TERM HUP QUIT PIPE); exec @ARGV' /usr/bin/script -q out "$@" < /dev/null > /dev/null 2>&1 &
  follow=$!
  until_ shows 50
}
# closes SETS: closes the terminal, and the first brightness has to be back.
closes() {
  kill -9 $follow
  { wait $follow; } 2> /dev/null || true
  /bin/rm -f busy
  until_ nobody_left
  [ ! -f by_script ] || fail "follow.sh had to put it back"
  [ "$(paste -sd ' ' sets)" = "$1" ] && shows 89 || fail "it should send $1"
  no_files || fail "it leaves files behind"
}
nobody_left() { ! /usr/bin/pgrep -f "$PWD/" > /dev/null; }
# The program has a group of its own. Its first argument is a file in this folder.
program() { /usr/bin/pgrep -P $follow -x dispsync-follow; }
has_group() { kill -0 -- -$follow 2> /dev/null || gone $follow; }
fail() { echo "FAIL $name: $*"; echo "  sets: $(paste -sd ' ' sets), now $(cat now)"; sed 's/^/  /' out; kill -9 -- -$follow 2> /dev/null; /usr/bin/pkill -9 -f "$PWD/"; exit 1; }
# until COMMAND...: waits until it is true. All runs wait for what has to happen, and none for a
# time. Two minutes only end a run that would never do so.
until_() { local end=$((SECONDS + 120)); while ! "$@"; do [ $SECONDS -lt $end ] || fail "waited for: $*"; sleep 0.05; done; }
# put VALUE FILE: in one step, so that nobody reads half of it.
put() { echo "$1" > "$2.put"; mv "$2.put" "$2"; }
interrupt() { kill -${1:-INT} -- -$follow 2> /dev/null || true; }
said() { grep -q -- "$1" out; }
shows() { [ "$(cat now)" = "$1" ]; }
gone() { ! kill -0 "$1" 2> /dev/null; }
all_gone() { ! /usr/bin/pgrep -g $follow . > /dev/null && ! /usr/bin/pgrep -f "$PWD/" > /dev/null; }
# Lyren itself makes a tmp.XXXXXX for a moment, which stays if it gets a kill -9 just then.
no_files() { [ -z "$(ls -d tmp/follow.* 2> /dev/null)" ]; }
# ends STATUS SETS NOW: how it has to end, and what has to be sent by then.
ends() {
  local status=0
  until_ all_gone
  { wait $follow; } 2> /dev/null || status=$?
  [ $status = "$1" ] || fail "status $status and not $1"
  [ "$(paste -sd ' ' sets)" = "$2" ] || fail "it should send $2"
  shows "$3" || fail "it should end at $3"
  no_files || fail "it leaves files behind"
}
looked() { local n; n=$(wc -l < looks); until_ more_looks $((n + $1)); }
more_looks() { [ "$(wc -l < looks)" -ge "$1" ]; }
only_read() { ! grep -qvE '^dispext[0-9]+ 820110ac$' asked; }

follows_and_puts_back() { start; until_ shows 50; put 100 nits; until_ shows 25; interrupt; ends 0 "50 25 89" 89; said "DELL U2723QX is back at 89" || fail; }
stops_on_TERM() { start; until_ shows 50; kill -TERM $follow; ends 0 "50 89" 89; }
program_gets_INT() { start; until_ shows 50; kill -INT "$(program)"; ends 0 "50 89" 89; }
program_gets_TERM() { start; until_ shows 50; kill -TERM "$(program)"; ends 0 "50 89" 89; }
program_gets_HUP() { start; until_ shows 50; kill -HUP "$(program)"; ends 0 "50 89" 89; }
terminal_closes() { in_terminal follow; closes "50 89"; }
# It gets to know that when it says the next thing, and then sends nothing else before.
terminal_closes_as_it_speaks() { in_terminal follow --verbose; : > busy; until_ test -f waits; put 100 nits; closes "50 89"; }
terminal_closes_without_the_script() { in_terminal dispsync-follow "$PWD/tmp/follow.old" $$; closes "50 89"; }
stops_on_HUP() { start; until_ shows 50; interrupt HUP; ends 0 "50 89" 89; }
stops_on_QUIT() { start; until_ shows 50; interrupt QUIT; ends 0 "50 89" 89; }
stops_on_many() { start; until_ shows 50; for s in INT INT TERM HUP INT; do interrupt $s; done; ends 0 "50 89" 89; }
# As early as possible, and then a bit later each time. It may only end before it has started,
# or end well, and never leave the monitor changed.
stops_at_once() { start; stops_early; }
stops_early() {
  interrupt; until_ all_gone; shows 89 || fail "not back"
  local status=0; { wait $follow; } 2> /dev/null || status=$?
  [ $status = 0 ] || [ ! -s looks ] || fail "status $status"
}
stops_with_the_program() { start; until_ program > /dev/null; stops_early; }
stops_after_the_first_look() { start; until_ more_looks 1; stops_early; }
stops_after_the_first_answer() { start; until_ test -s asked; stops_early; }
stops_during_a_send() { : > slow; start; until_ test -s sets; for s in INT TERM HUP; do interrupt $s; done; ends 0 "50 89" 89; }
stops_during_a_restore() { : > slow; start; until_ shows 50; interrupt; until_ more_sets 2; interrupt; interrupt HUP; ends 0 "50 89" 89; }
stops_during_the_last_restore() { : > slow; start; until_ shows 50; kill -9 "$(program)"; until_ more_sets 2; interrupt; interrupt HUP; ends 1 "50 89" 89; }
more_sets() { [ "$(wc -l < sets)" -ge "$1" ]; }
program_is_killed() { start; until_ shows 50; kill -9 "$(program)"; ends 1 "50 89" 89; said "ended with status 137" || fail; }
runs_out_of_memory() { use greedy; start; ends 1 "50 89" 89; said "ran out of memory" && said "ended with status 1" || fail; }
script_is_killed() { start; until_ shows 50; kill -9 $follow; until_ shows 89; until_ all_gone; [ "$(paste -sd ' ' sets)" = "50 89" ] || fail; }
nobody_reads() {
  perl -e 'setpgrp; exec @ARGV' bash -c 'follow 2>&1 | sed "/ set /q"' > out & follow=$!
  until_ shows 50; put 100 nits; until_ shows 89; until_ all_gone; [ "$(tail -1 sets)" = 89 ] || fail; no_files || fail "it leaves files behind"
}
nobody_ever_reads() {
  : > busy
  perl -e 'setpgrp; exec @ARGV' bash -c 'follow 2>&1 | { exec < /dev/null; : > deaf; }' & follow=$!
  until_ test -f deaf; until_ test -f waits; /bin/rm busy; until_ all_gone; [ -s asked ] || fail "it did not ask"; [ ! -s sets ] || fail "it sent something"
}
nobody_reads_and_it_is_stopped() {
  perl -e 'setpgrp; $SIG{INT} = "DEFAULT"; exec @ARGV' bash -c 'follow 2>&1 | sed "/ set /q"' > out & follow=$!
  until_ shows 50; interrupt; until_ shows 89; until_ all_gone
}
app_runs() { put 0 pgrep; start; ends 1 "" 89; said "Dispsync is running" || fail; [ ! -s asked ] || fail "it asked"; }
pgrep_fails() { put 3 pgrep; start; ends 1 "" 89; said "pgrep failed" || fail; [ ! -s asked ] || fail "it asked"; }
dry_run() {
  put 0 pgrep; start --dry-run --verbose; until_ said "from 89 to 50 of 100. Nothing was sent"; put 100 nits
  until_ said "from 89 to 25 of 100"; interrupt; ends 0 "" 89; only_read || fail "it sent something"
  [ "$(grep -c would out)" = 2 ] || fail
}
wavering() { put "209 210" nits; start; until_ said "to 5"; looked 25; interrupt; ends 0 "$(head -1 sets) 89" 89; }
no_change() { put 50 now; start; looked 8; interrupt; ends 0 "" 50; said "Nothing was changed" || fail; }
failed_send() { put "fail" faults; start; until_ shows 50; interrupt; ends 0 "50 50 89" 89; }
half_a_send() { put "half" faults; start; until_ said "answers again"; interrupt; ends 0 "50 89" 89; }
ignored_send() { use awake; put ignore faults; start; until_ said "does not take"; until_ shows 50; interrupt; ends 0 "50 50 89" 89; }
failed_restore() { printf 'ok\nfail\nfail\n' > faults; start; until_ shows 50; interrupt; ends 0 "50 89 89 89" 89; }
restore_by_script() { printf 'ok\nfail\nfail\nfail\n' > faults; start; until_ shows 50; interrupt; ends 1 "50 89 89 89 89" 89; }
no_way_back() { start; until_ shows 50; /bin/rm answers; interrupt; ends 1 50 50; said "Set it by hand: monitor put-back 89 'DELL U2723QX'" || fail; }
silent_monitor() { /bin/rm answers; start; until_ said "no usable answer"; interrupt; ends 0 "" 89; }
silent_for_a_while() { start; until_ shows 50; /bin/rm answers; put 100 nits; until_ said "was not sent\|no usable answer"; : > answers; until_ shows 25; interrupt; ends 0 "50 25 89" 89; }
unplugged() { start; until_ shows 50; : > monitors; put 100 nits; until_ said "no external monitor"; put "dispext1 DELL U2723QX" monitors; until_ shows 25; grep -q '^dispext1 8403' asked || fail; interrupt; ends 0 "50 25 89" 89; }
another_monitor() { start; until_ shows 50; put "dispext0 LG HDR 4K" monitors; put 100 nits; until_ said "no external monitor matches"; looked 6; shows 50 || fail; put "dispext0 DELL U2723QX" monitors; until_ shows 25; interrupt; ends 0 "50 25 89" 89; }
two_monitors() { echo "dispext1 LG HDR 4K" >> monitors; start; until_ said "more than one"; interrupt; ends 0 "" 89; [ ! -s asked ] || fail "it asked"; }
the_second() { echo "dispext1 LG HDR 4K" >> monitors; start lg; until_ shows 50; interrupt; ends 0 "50 89" 89; ! grep -q dispext0 asked || fail; }
lid() { start; until_ shows 50; put 0 nits; until_ said "is off"; looked 3; put 100 nits; until_ shows 25; [ "$(grep -c "is off" out)" = 1 ] || fail "it says it again"; interrupt; ends 0 "50 25 89" 89; }
adjustments() { start -28.88 11.59; until_ shows 41; interrupt; ends 0 "41 89" 89; }
adjustments_and_name() { start -28.88 11.59 dell; until_ shows 41; interrupt; ends 0 "41 89" 89; }
maximum() { put 255 max; start; until_ shows 128; put 500 nits; until_ shows 255; interrupt; ends 0 "128 255 89" 89; }
conflict() { use awake; start; until_ shows 50; put 20 held; ends 1 "50 50" 20; said "something else keeps changing DELL U2723QX" || fail; }
above_at_first() { put 101 now; start; until_ said "a brightness of 101, above its maximum of 100"; looked 8; interrupt; ends 0 "" 101; said "Nothing was changed" && only_read || fail; }
above_in_a_dry_run() { put 101 now; start --dry-run; until_ said "above its maximum of 100"; looked 8; interrupt; ends 0 "" 101; ! said would || fail; }
above_and_then_not() { put 101 now; start; until_ said "above its maximum"; put 89 now; until_ shows 50; said "89 of 100 at the start" || fail; interrupt; ends 0 "50 89" 89; }
# It was changed before, so the first brightness still comes back, by the program or the script.
above_later() { start; until_ shows 50; put 101 now; until_ said "above its maximum"; put 100 nits; looked 8; shows 101 || fail "it was changed"; interrupt; ends 0 "50 89" 89; }
above_later_by_script() { start; until_ shows 50; put 101 now; until_ said "above its maximum"; kill -9 "$(program)"; ends 1 "50 89" 89; }
above_for_a_while() { start; until_ shows 50; put 101 now; until_ said "above its maximum"; put 60 now; until_ said "within its maximum again"; until_ shows 50; interrupt; ends 0 "50 50 89" 89; }
unsaved() { : > locked; start; until_ all_gone; chmod 700 tmp; ends 1 "" 89; said "could not be saved" || fail; }
no_helper() { /bin/rm -f bin/dispsync-headroom; start; until_ said "dispsync-headroom"; interrupt; ends 0 "" 89; }
app_starts_later() { use wary; start; until_ shows 50; put 0 pgrep; ends 1 50 50; said "left to it" || fail; }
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
  put 100 max; put 89 now; put 200 nits; put 1 pgrep; put "dispext0 DELL U2723QX" monitors
  export TMPDIR="$PWD/tmp" PATH="$PWD/bin:$PATH"
  $name
  : > passed
}
all="follows_and_puts_back stops_on_TERM program_gets_INT program_gets_TERM program_gets_HUP
  terminal_closes terminal_closes_as_it_speaks terminal_closes_without_the_script stops_on_HUP stops_on_QUIT stops_on_many stops_at_once
  stops_with_the_program stops_after_the_first_look stops_after_the_first_answer
  stops_during_a_send stops_during_a_restore stops_during_the_last_restore
  program_is_killed runs_out_of_memory script_is_killed nobody_reads nobody_ever_reads nobody_reads_and_it_is_stopped app_runs pgrep_fails
  dry_run wavering no_change failed_send half_a_send ignored_send failed_restore restore_by_script
  no_way_back silent_monitor silent_for_a_while unplugged another_monitor two_monitors the_second lid
  adjustments adjustments_and_name maximum above_at_first above_in_a_dry_run above_and_then_not above_later
  above_later_by_script above_for_a_while conflict unsaved no_helper wrong_words
  app_starts_later"
runs=0
for name in ${*:-$all}; do (run "$name") & runs=$((runs + 1)); done
wait
for name in ${*:-$all}; do
  [ $# = 0 ] || { echo "$name:"; sed 's/^/  /' "$dir/$name/out"; }
  [ -f "$dir/$name/passed" ] || { echo "not passed: $name"; failed=yes; }
done
[ -z "${failed-}" ] || exit 1
echo "$runs runs of follow"
