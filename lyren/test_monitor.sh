#!/bin/bash
# Tests monitor and try_set.sh with stand-ins for ioreg, pgrep and dispsync-ddc on PATH, and
# ddc.c with a pretended IOKit. Needs no monitor and asks none.
# Usage: ./test_monitor.sh PATH_TO_LYR
set -euo pipefail
cd "$(dirname "$0")"
lyr=$(realpath "$1")
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

"$lyr" test ddc_test.lyr
cc -O2 -Wall -Wextra ddc_helper_test.c -o "$dir/helper_test" -framework CoreFoundation
"$dir/helper_test" > /dev/null

"$lyr" build --dialect full monitor.lyr --out monitor > /dev/null 2>&1
# These must not build. rejected TITLE MESSAGE FILE CHANGE: the change to FILE is for sed.
rejected() {
  local refused
  /bin/rm -rf "$dir/reject"
  mkdir "$dir/reject"
  cp monitor.lyr ddc.lyr "$dir/reject"
  sed "$4" "$3" > "$dir/reject/$3"
  ! cmp -s "$3" "$dir/reject/$3" || { echo "FAIL $1: the changed $3 is the same"; exit 1; }
  if refused=$(cd "$dir/reject" && "$lyr" build --dialect full monitor.lyr --out reject 2>&1) ||
    [[ $refused != *"error[N30] $2"* ]]; then
    printf 'FAIL %s was not refused with "%s"\n%s\n' "$1" "$2" "$refused"; exit 1
  fi
}
rejected "a value that nobody compared with the maximum" "Nothing proves what the function asks for" ddc.lyr 's/when wanted ≤ max ->/when wanted ≤ 65535 ->/'
rejected "a maximum that does not come from a reply" "Nothing here has the name set_order" monitor.lyr 's/ddc.order_after (string.view a.said) n with/some (ddc.set_order 65535 n) with/'

good=6e88020010000064004b8b00
bad=6e88020010000064004b8c00       # the checksum
null=6e80be000000000000000000
unsupported=6e88020110000064004b8a00

cat > "$dir/ioreg" <<STUB
#!/bin/bash
[ "\$*" = "-rc IOMobileFramebufferShim" ] || exit 9
cat "$dir/displays"
exit \$(cat "$dir/ioreg.status")
STUB
# Each line of "answers" is STATUS and what the helper prints. The last one is repeated.
cat > "$dir/dispsync-ddc" <<STUB
#!/bin/bash
echo "\$*" >> "$dir/asked"
line=\$(sed -n "\$(wc -l < "$dir/asked" | tr -d ' ')p" "$dir/answers")
[ -n "\$line" ] || line=\$(tail -1 "$dir/answers")
set -- \$line
echo "\${2-}"
exit \$1
STUB
chmod +x "$dir/ioreg" "$dir/dispsync-ddc"

display() { printf '+-o IOMobileFramebufferShim  <class>\n  |   "IONameMatched" = "%s,t605x"\n' "$1"
  [ -z "${2-}" ] || printf '  |   "DisplayAttributes" = {"ProductAttributes"={"ProductName"="%s","ProductID"=1}}\n' "$2"; }

n=0
# try TITLE STATUS OUTPUT ASKED ANSWERS [ARGUMENT...]: ANSWERS are split at commas, and
# ASKED is how often the helper has to be asked. If "sets" is given, the second of these
# times has to be that request, and all others only read.
sets=
try() {
  local title=$1 status=$2 wanted=$3 asked=$4 got code=0
  tr ',' '\n' <<< "$5" > "$dir/answers"
  shift 5
  : > "$dir/asked"
  got=$(PATH="$dir:$PATH" ./monitor "$@" 2>&1 | grep -v "^env: ") || code=$?
  if [ "$got" != "$wanted" ] || [ $code != "$status" ] || [ "$(wc -l < "$dir/asked" | tr -d ' ')" != "$asked" ]; then
    printf 'FAIL %s\n  wanted (status %s, asked %s): %s\n  got (status %s): %s\n  asked: %s\n' \
      "$title" "$status" "$asked" "$wanted" "$code" "$got" "$(cat "$dir/asked")"
    exit 1
  fi
  if [ "$(grep -nvE '^dispext[0-9]+ 820110ac$' "$dir/asked")" != "${sets:+2:$sets}" ]; then
    echo "FAIL $title: $(cat "$dir/asked")"; exit 1
  fi
  n=$((n + 1))
}
gave_up="monitor: DELL U2723QX: no usable answer over DDC in 4 tries (check that DDC/CI is on in the monitor's menu). The last one:"

echo 0 > "$dir/ioreg.status"
(display disp0; display dispext0 "DELL U2723QX"; display dispext1) > "$dir/displays"
try "a good reply" 0 "DELL U2723QX: brightness 75 of 100" 1 "0 $good"
try "a part of the name" 0 "DELL U2723QX: brightness 75 of 100" 1 "0 $good" dell
try "a good reply after three bad ones" 0 "DELL U2723QX: brightness 75 of 100" 4 "0 $bad,0 $null,1,0 $good"
try "a bad checksum" 1 "$gave_up a wrong checksum" 4 "0 $bad"
try "a short reply" 1 "$gave_up only 5 bytes" 4 "0 6e88020010"
try "no bytes" 1 "$gave_up only 0 bytes" 4 "0"
try "another opcode" 1 "$gave_up a reply to another request (3)" 4 "0 6e88030010000064004b8a00"
try "a null reply" 1 "$gave_up an empty reply, the monitor is busy or does not know the request" 4 "0 $null"
try "a failed transfer" 1 "$gave_up the I2C transfer failed" 4 "1"
try "an unsupported setting" 1 "monitor: DELL U2723QX: it does not support brightness over DDC" 1 "0 $unsupported"
try "no connection" 1 "monitor: DELL U2723QX: there is no DDC connection to it" 1 "3"
try "a helper that refuses" 1 "monitor: DELL U2723QX: the helper refused the request" 1 "2"

try "a dry run" 0 "DELL U2723QX is at 75 of 100. 50 would be 84031000329a. Nothing was sent." 1 "0 $good" would-set 50
try "a dry run above the maximum" 1 "monitor: DELL U2723QX goes up to 100, so 101 is not possible" 1 "0 $good" would-set 101
usage=$'\nusage: monitor [NAME]\n       monitor set VALUE [NAME]\n       monitor would-set VALUE [NAME]'
try "a dry run without a number" 2 "monitor: VALUE has no digit at offset 0$usage" 0 "0 $good" would-set x
try "a dry run without a value" 2 "monitor: would-set needs a VALUE$usage" 0 "0 $good" would-set

at50=6e880200100000640032f200
name="monitor: DELL U2723QX:"
sets="dispext0 84031000329a 0064"
try "a set" 0 "DELL U2723QX: brightness set from 75 to 50 of 100" 3 "0 $good,0,0 $at50" set 50
try "a set with a name" 0 "DELL U2723QX: brightness set from 75 to 50 of 100" 3 "0 $good,0,0 $at50" set 50 dell
try "a set to the present value" 0 "DELL U2723QX: brightness set from 50 to 50 of 100" 3 "0 $at50,0,0 $at50" set 50
try "a monitor that takes its time" 0 "DELL U2723QX: brightness set from 75 to 50 of 100" 10 \
  "0 $good,0,0 $good,0 $bad,1,0 $null,0 $good,0 $good,0 $good,0 $at50" set 50
try "a monitor that takes no value" 1 "$name 50 was sent, but it still reports 75" 10 "0 $good,0,0 $good" set 50
try "another value read back" 1 "$name 50 was sent, but it reports 80. It was at 75, so something else may have changed it" \
  10 "0 $good,0,0 6e8802001000006400509000" set 50
try "no answer after a set" 1 "$name 50 was sent, but it gave no usable answer afterwards, so its brightness is not known. It was at 75" \
  10 "0 $good,0,0 $bad" set 50
try "a failed set" 1 "$name 50 was not sent, or only in part: the I2C transfer failed. It was at 75" 2 "0 $good,1" set 50
try "a refused set" 1 "$name 50 was not sent, or only in part: the helper refused the request. It was at 75" 2 "0 $good,2" set 50
try "a helper that hangs" 1 "$name 50 was not sent, or only in part: dispsync-ddc ended with status 142. It was at 75" 2 "0 $good,142" set 50
try "a monitor that goes away" 1 "$name 50 was sent, but not read back: there is no DDC connection to it. It was at 75" 3 "0 $good,0,3" set 50
sets="dispext0 8403100064cc 0064"
try "a set to the maximum" 0 "DELL U2723QX: brightness set from 75 to 100 of 100" 3 "0 $good,0,0 6e880200100000640064a400" set 100
sets=
try "a set above the maximum" 1 "monitor: DELL U2723QX goes up to 100, so 101 is not possible" 1 "0 $good" set 101
try "a set after a bad reply" 1 "$gave_up a wrong checksum" 4 "0 $bad" set 50
try "a set of 65536" 2 "monitor: VALUE is too large$usage" 0 "0 $good" set 65536
try "a set of -1" 2 "monitor: VALUE has no digit at offset 0$usage" 0 "0 $good" set -1
try "a set without a value" 2 "monitor: set needs a VALUE$usage" 0 "0 $good" set
try "a set with too many words" 2 "monitor: too many arguments$usage" 0 "0 $good" set 50 dell x
try "too many words" 2 "monitor: too many arguments$usage" 0 "0 $good" dell 50

try "another monitor" 1 'monitor: no external monitor matches "Eizo". Found: DELL U2723QX' 0 "0 $good" Eizo
display dispext2 "LG HDR 4K" >> "$dir/displays"
try "two monitors" 1 "monitor: more than one external monitor matches, so give a part of its name. Found: DELL U2723QX, LG HDR 4K" 0 "0 $good"
try "the second of two" 0 "LG HDR 4K: brightness 75 of 100" 1 "0 $good" lg
grep -q '^dispext2 ' "$dir/asked" || { echo "FAIL the wrong port: $(cat "$dir/asked")"; exit 1; }
display disp0 > "$dir/displays"
try "no monitor" 1 "monitor: no external monitor was found" 0 "0 $good"
echo 1 > "$dir/ioreg.status"
try "ioreg fails" 1 "monitor: ioreg ended with status 1" 0 "0 $good"

echo 0 > "$dir/ioreg.status"
display dispext0 "DELL U2723QX" > "$dir/displays"
/bin/rm "$dir/dispsync-ddc"
try "no helper" 1 "monitor: DELL U2723QX: dispsync-ddc is not on PATH" 0 "0 $good" 2> /dev/null


# try_set.sh, in folders with stand-ins only, so the real helper is not on its PATH. Its
# monitor is a file with the brightness. Each trial gets a copy, and they run side by side.
trial=$dir/trial
mkdir "$trial"
cp try_set.sh monitor "$trial"
printf '#!/bin/bash\ncat "$(dirname "$0")/displays"\n' > "$trial/ioreg"
display dispext0 "DELL U2723QX" > "$trial/displays"
printf '#!/bin/bash\n' > "$trial/build_monitor.sh"
cat > "$trial/pgrep" <<'STUB'
#!/bin/bash
[ "$*" = "-x dispsync" ] || exit 3
cd "$(dirname "$0")"
echo asked >> pgreps
status=$(sed -n "$(wc -l < pgreps | tr -d ' ')p" pgrep.statuses)
exit "${status:-1}"
STUB
# "faults" has a word for each request that sets, in order: ok, fail (the transfer fails),
# half (the same, but the value arrives), ignore, or a signal that the script gets after the
# value has arrived.
cat > "$trial/dispsync-ddc" <<'STUB'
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
fault=$(sed -n "$(wc -l < sets | tr -d ' ')p" faults)
case $fault in
  fail) exit 1 ;;
  ignore) exit 0 ;;
esac
tail -1 sets > now
case $fault in
  half) exit 1 ;;
  INT) kill -INT -- -$(cat group) ;;
  TERM | HUP) kill -$fault $(cat group) ;;
esac
exit 0
STUB
chmod +x "$trial"/*

# trial TITLE STATUS LAST_LINE SETS NOW FAULTS [START] [PGREP_STATUSES]: SETS are the values
# that have to be sent, and NOW is the brightness at the end. The script gets its own process
# group, as in a terminal, so that INT reaches all of it like Ctrl-C.
trials=0
trial() {
  trials=$((trials + 1))
  /bin/cp -R "$dir/trial" "$dir/trial.$trials"
  (one_trial "$dir/trial.$trials" "$@" && echo passed > "$dir/trial.$trials/result") &
}
one_trial() {
  local trial=$1 title=$2 status=$3 last=$4 wanted=$5 now=$6 code=0 got start
  shift
  tr ' ' '\n' <<< "$6" > "$trial/faults"
  echo "${7:-89}" > "$trial/now"
  tr ' ' '\n' <<< "${8:-1}" > "$trial/pgrep.statuses"
  : > "$trial/asked"; : > "$trial/sets"; : > "$trial/pgreps"
  start=$SECONDS
  got=$(PATH="$trial:$PATH" perl -e 'setpgrp; $SIG{$_} = "DEFAULT" for qw(INT TERM HUP PIPE);
    open F, ">", shift; print F $$; close F; exec @ARGV' "$trial/group" "$trial/try_set.sh" lyr 2>&1) || code=$?
  if [ $code != "$status" ] || [[ $(tail -1 <<< "$got") != $last ]] || [ "$(paste -sd ' ' "$trial/sets")" != "$wanted" ] ||
    [ "$(cat "$trial/now")" != "$now" ] || [ $((SECONDS - start)) -ge 30 ]; then
    printf 'FAIL try_set.sh, %s\n  wanted status %s, sets %s, at the end %s\n  got status %s, sets %s, at the end %s, after %s s:\n%s\n' \
      "$title" "$status" "$wanted" "$now" "$code" "$(paste -sd ' ' "$trial/sets")" "$(cat "$trial/now")" $((SECONDS - start)) "$got"
    return 1
  fi
  # While the app runs, the monitor is not even asked.
  if [ "${8:-1}" = 0 ] && [ -s "$trial/asked" ]; then echo "FAIL $title: it asked the monitor"; return 1; fi
}
back="The old brightness is back."
trial "all well" 0 "ok: DELL U2723QX went from 89 to 84 and back" "84 89" 89 ok
trial "at 5" 0 "ok: * from 5 to 0 and back" "0 5" 5 ok 5
trial "at 4" 0 "ok: * from 4 to 9 and back" "9 4" 4 ok 4
trial "a failed first write" 1 "$back" "84 89" 89 fail
trial "a first write that arrives and fails" 1 "$back" "84 89" 89 half
trial "a monitor that ignores the first write" 1 "$back" "84 89" 89 ignore
trial "a failed second write" 1 "$back" "84 89 89" 89 "ok fail"
trial "a second and third write that fail" 1 "$back" "84 89 89 89" 89 "ok fail fail"
trial "Ctrl-C between the writes" 130 "$back" "84 89" 89 INT
trial "a termination between the writes" 143 "$back" "84 89" 89 TERM
trial "a closed terminal between the writes" 129 "$back" "84 89" 89 HUP
trial "Ctrl-C, and again while it sets the old value" 130 "$back" "84 89" 89 "INT INT"
trial "no way back" 1 "FAIL * Set it by hand: *./monitor set 89 'DELL U2723QX'" "84 89 89 89 89" 84 "ok fail fail fail fail"
trial "a running app" 1 "Dispsync is running*" "" 89 ok 89 0
trial "an app that starts during the build" 1 "Dispsync is running*" "" 89 ok 89 "1 0"
trial "a pgrep that fails" 1 "pgrep failed*" "" 89 ok 89 3
display dispext0 "LG HDR 4K" > "$trial/displays"
trial "another monitor" 1 'monitor: no external monitor matches "dell"*' "" 89 ok
display dispext0 "DELL U2723QX" > "$trial/displays"

# Nobody reads the output any more after the first write.
cp -R "$trial" "$dir/closed"
echo 89 > "$dir/closed/now"; echo ok > "$dir/closed/faults"; echo 1 > "$dir/closed/pgrep.statuses"
PATH="$dir/closed:$PATH" "$dir/closed/try_set.sh" lyr 2>&1 | while read -r line; do [[ $line != *"set from"* ]] || break; done || true
wait
if [ "$(cat "$dir/closed/now")" != 89 ] || [ "$(head -2 "$dir/closed/sets" | paste -sd ' ' -)" != "84 89" ]; then
  echo "FAIL try_set.sh, without a reader: $(cat "$dir/closed/sets")"; exit 1
fi
for i in $(seq $trials); do [ -f "$dir/trial.$i/result" ] || exit 1; done
trials=$((trials + 1))

echo "ok: $n runs of monitor, $trials of try_set.sh, and 2 changes of the code refused by the build"
