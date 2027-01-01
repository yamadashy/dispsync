#!/bin/bash
# Tests scripts/lyren-try-set.sh in folders with stand-ins only, for ioreg, pgrep,
# dispsync-ddc and the build, so the real helper is not on its PATH. Their monitor is a file
# with the brightness. Each trial gets a copy, and they run side by side.
# scripts/lyren-build.sh has to run first.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

display() { printf '+-o IOMobileFramebufferShim  <class>\n  |   "IONameMatched" = "%s,t605x"\n' "$1"
  [ -z "${2-}" ] || printf '  |   "DisplayAttributes" = {"ProductAttributes"={"ProductName"="%s","ProductID"=1}}\n' "$2"; }

# The layout of the repository, with the stand-ins and their files in lyren/bin.
trial=$dir/trial/lyren/bin
mkdir -p "$trial" "$dir/trial/scripts"
cp scripts/lyren-try-set.sh "$dir/trial/scripts"
cp lyren/bin/monitor "$trial"
printf '#!/bin/bash\ncat "$(dirname "$0")/displays"\n' > "$trial/ioreg"
display dispext0 "DELL U2723QX" > "$trial/displays"
printf '#!/bin/bash\n' > "$dir/trial/scripts/lyren-build.sh"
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
chmod +x "$trial"/* "$dir/trial/scripts"/*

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
  local root=$1 trial=$1/lyren/bin title=$2 status=$3 last=$4 wanted=$5 now=$6 code=0 got start
  shift
  tr ' ' '\n' <<< "$6" > "$trial/faults"
  echo "${7:-89}" > "$trial/now"
  tr ' ' '\n' <<< "${8:-1}" > "$trial/pgrep.statuses"
  : > "$trial/asked"; : > "$trial/sets"; : > "$trial/pgreps"
  start=$SECONDS
  got=$(PATH="$trial:$PATH" perl -e 'setpgrp; $SIG{$_} = "DEFAULT" for qw(INT TERM HUP PIPE);
    open F, ">", shift; print F $$; close F; exec @ARGV' "$trial/group" "$root/scripts/lyren-try-set.sh" lyr 2>&1) || code=$?
  if [ $code != "$status" ] || [[ $(tail -1 <<< "$got") != $last ]] || [ "$(paste -sd ' ' "$trial/sets")" != "$wanted" ] ||
    [ "$(cat "$trial/now")" != "$now" ] || [ $((SECONDS - start)) -ge 30 ]; then
    printf 'FAIL %s\n  wanted status %s, sets %s, at the end %s\n  got status %s, sets %s, at the end %s, after %s s:\n%s\n' \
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
trial "no way back" 1 "FAIL * Set it by hand: *lyren/bin/monitor put-back 89 'DELL U2723QX'" "84 89 89 89 89" 84 "ok fail fail fail fail"
trial "a monitor above its maximum" 1 "DELL U2723QX reports a brightness of 101, above its maximum of 100.*Nothing was changed." "" 101 ok 101
trial "a running app" 1 "Dispsync is running*" "" 89 ok 89 0
trial "an app that starts during the build" 1 "Dispsync is running*" "" 89 ok 89 "1 0"
trial "a pgrep that fails" 1 "pgrep failed*" "" 89 ok 89 3
display dispext0 "LG HDR 4K" > "$trial/displays"
trial "another monitor" 1 'monitor: no external monitor matches "dell"*' "" 89 ok
display dispext0 "DELL U2723QX" > "$trial/displays"

# Nobody reads the output any more after the first write.
/bin/cp -R "$dir/trial" "$dir/closed"
closed=$dir/closed/lyren/bin
echo 89 > "$closed/now"; echo ok > "$closed/faults"; echo 1 > "$closed/pgrep.statuses"
PATH="$closed:$PATH" "$dir/closed/scripts/lyren-try-set.sh" lyr 2>&1 | while read -r line; do [[ $line != *"set from"* ]] || break; done || true
wait
if [ "$(cat "$closed/now")" != 89 ] || [ "$(head -2 "$closed/sets" | paste -sd ' ' -)" != "84 89" ]; then
  echo "FAIL without a reader: $(cat "$closed/sets")"; exit 1
fi
for i in $(seq $trials); do [ -f "$dir/trial.$i/result" ] || exit 1; done
trials=$((trials + 1))

echo "$trials trials"
