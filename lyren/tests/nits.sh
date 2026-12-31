#!/bin/bash
# Tests nits with a stand-in ioreg and headroom helper on PATH, one canned answer of each for
# every reading. scripts/lyren-build.sh has to run first.
# Usage: tests/nits.sh PATH_TO_LYR
set -eu
lyr=$(realpath "$1")
cd "$(dirname "$0")/../bin"
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

n=0
# frame IOREG [STATUS] [HEADROOM], the headroom times 2^23 or a word that is none
frame() { n=$((n + 1)); printf "$1" > "$dir/$n"; echo "${2:-0}" > "$dir/$n.status"; echo "${3:-8388608}" > "$dir/$n.headroom"; }
entry() { printf '+-o IOMobileFramebufferShim  <class>\\n  |   "IONameMatched" = "%s,t605x"\\n%s' "$1" "${2:+  |   \"IOMFBBrightnessLevel\" = $2\\n}"; }
other=$(entry dispext0 65536)

frame "$(entry disp0 9437051)$other"    # 144.0 nits, the first reading
frame "$(entry disp0 9437051)$other"    # no change
frame "$(entry disp0 9470000)$other"    # half a nit is jitter
frame "$(entry disp0 13107200)$other"   # 200 nits
frame "$(entry disp0 13172735)$other"   # one unit less than a nit more
frame "$(entry disp0 13172736)$other"   # a nit more
frame "$(entry disp0 26214400)$other"   # 400 nits
frame "$(entry disp0 35352740)$other"   # above what the monitor has
frame "$other"                          # no disp0
frame "$other"                          # the same message is not repeated
frame "$(entry disp0)$other"            # no level, and that of dispext0 is not taken
frame 'garbage\n'
frame "$(entry disp0 12x4)$other"
frame "$(entry disp0 99999999999)$other"
frame "$(entry disp0 943 | sed 's/\\n$//')"   # cut off inside the number
frame '\377\376'                        # no text
frame "$(entry disp0 9437051)$other" 1  # ioreg failed
frame "$(entry disp0 0)$other"
frame "$(entry disp0 6553600)$other"    # 100 nits, back to normal
frame "$(entry disp0 26214400)$other" 0 33554432   # HDR: 400 nits at 4 are the same 100
frame "$(entry disp0 26214400)$other" 0 16777216   # 400 nits at 2
frame "$(entry disp0 6553600)$other" 0 4194304     # a headroom of 0.5 counts as 1
frame "$(entry disp0 6553600)$other" 0 nan
frame "$(entry disp0 6553600)$other" 0 2147483649  # more than 256
frame "$(entry disp0 6553600)$other" 0 fails

# Both stand-ins find their files beside them, and "count" says which reading this is, since
# ioreg is asked first. "programs" has the process that asked each time.
cat > "$dir/ioreg" <<STUB
#!/bin/bash
[ "\$*" = "-w 2000 -rc IOMobileFramebufferShim" ] || exit 9
cd "\$(dirname "\$0")"
i=\$(( \$(cat count 2> /dev/null || echo 0) + 1 ))
[ \$i -gt $n ] && i=$n
echo \$i > count.new; mv count.new count
echo \$PPID >> programs
cat "\$i"
exit \$(cat "\$i.status")
STUB
cat > "$dir/dispsync-headroom" <<'STUB'
#!/bin/bash
cd "$(dirname "$0")"
said=$(cat "$(cat count).headroom")
[ "$said" = fails ] && exit 1
echo "$said"
STUB
chmod +x "$dir/ioreg" "$dir/dispsync-headroom"
cp nits dispsync-nits "$dir"

cat > "$dir/expected" <<'OUT'
built-in 144.0 nits, monitor 36 %
built-in 200.0 nits, monitor 50 %
built-in 201.0 nits, monitor 50 %
built-in 400.0 nits, monitor 100 %
built-in 539.4 nits, monitor 100 %
cannot read the brightness: no built-in display in the ioreg output
cannot read the brightness: no brightness level for the built-in display
cannot read the brightness: no built-in display in the ioreg output
cannot read the brightness: the brightness level has no digit at offset 2
cannot read the brightness: the brightness level is too large
cannot read the brightness: the ioreg output is cut off
cannot read the brightness: ioreg did not run: it is no text
cannot read the brightness: ioreg ended with status 1
cannot read the brightness: the built-in display is off (0 nits)
built-in 100.0 nits, monitor 25 %
built-in 200.0 nits, monitor 50 %
built-in 100.0 nits, monitor 25 %
cannot read the brightness: the HDR headroom has no digit at offset 0
cannot read the brightness: the HDR headroom is too large
cannot read the brightness: dispsync-headroom ended with status 1
OUT

# The adjustments of the app: 20 % at 0 nits, and 10 % less at 400. Bad ones are refused.
once() { rm -f "$dir/count"; PATH="$dir:$PATH" nits once "$@" || echo "status $?"; }
[ "$(once -10 20)" = "built-in 144.0 nits, monitor 45 %" ] || { echo "FAIL with adjustments"; exit 1; }
[[ $(once 1) == *"go together"*"status 2" && $(once x 0) == *"BRIGHT has no digit"*"status 2" ]] ||
  { echo "FAIL bad adjustments were not refused"; exit 1; }
rm -f "$dir/count"

# The same program, but it reads faster and ends after 7 more readings, so that others go on.
mkdir "$dir/short" "$dir/source"
cp -R ../app ../.config.lyr "$dir/source"
sed -i '' 's/^let enough : u32 := 40000$/let enough : u32 := 7/; s/nanoseconds := 500000000,/nanoseconds := 100000000,/' "$dir/source/app/nits.lyr"
[ "$(diff ../app/nits.lyr "$dir/source/app/nits.lyr" | grep -c '^>')" = 2 ] || { echo "FAIL the limits are not changed"; exit 1; }
cp "$dir"/{[0-9]*,ioreg,dispsync-headroom,nits} "$dir/short"
(cd "$dir/source" && "$lyr" build --dialect full app/nits.lyr --out "$dir/short/dispsync-nits") > "$dir/log" 2>&1 || { cat "$dir/log"; exit 1; }

# until COMMAND...: waits until it is true. Two minutes only end a run that would never do so.
until_() { local end=$((SECONDS + 120)); while ! "$@"; do [ $SECONDS -lt $end ] || { echo "FAIL waited for: $*"; return 1; }; sleep 0.1; done; }
asked_all() { [ "$(cat "$1/count" 2> /dev/null)" = $n ]; }
# The last reading comes again and again, so another one says that the one before was printed.
asked_after() { [ "$(wc -l < "$1/programs")" -gt $2 ]; }
ended() { ! kill -0 "$1" 2> /dev/null; }

# follow FOLDER SIGNAL STATUS: until all readings are printed, and then the signal.
follow() {
  local at=$1 pid status=0
  PATH="$at:$PATH" perl -e '$SIG{$_} = "DEFAULT" for qw(INT TERM HUP); exec @ARGV' nits > "$at/actual" & pid=$!
  until_ asked_all "$at" || { kill $pid; return 1; }
  until_ asked_after "$at" $(($(wc -l < "$at/programs") + 1)) || { kill $pid; return 1; }
  kill -$2 $pid
  wait $pid || status=$?
  [ $status = "$3" ] || { echo "FAIL status $status after $2"; return 1; }
  ended "$(tail -1 "$at/programs")" || { echo "FAIL the program goes on after $2"; return 1; }
}
follow "$dir" TERM 143 & whole=$!
follow "$dir/short" INT 130 & short=$!
wait $whole
wait $short
diff "$dir/expected" "$dir/actual"
# Each new process says the present reading, so the last one comes again.
uniq "$dir/short/actual" | diff "$dir/expected" -
programs=$(sort -u "$dir/short/programs" | wc -l | tr -d ' ')
[ "$programs" -ge 4 ] || { echo "FAIL only $programs processes"; exit 1; }
echo "$n readings, and again by $programs processes in turn"
