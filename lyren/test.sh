#!/bin/bash
# Runs the unit tests, checks that wrong versions are refused, and tests nits with a stand-in
# ioreg and headroom helper on PATH, one canned answer of each for every reading.
# Usage: ./test.sh PATH_TO_LYR
set -eu
cd "$(dirname "$0")"
lyr=$(realpath "$1")
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

# What percent.lyr and readings.lyr calculate and read, one process for each file.
for suite in percent readings rising; do
  "$lyr" test "${suite}_test.lyr" > "$dir/$suite.log" 2>&1 & suites+=($!)
done
for pid in "${suites[@]}"; do wait "$pid" || { cat "$dir"/*.log; echo "FAIL unit tests"; exit 1; }; done
grep -h passed "$dir"/*.log

"$lyr" check --dialect full never_falls.lyr
"$lyr" build --dialect full nits.lyr --out nits > /dev/null 2>&1

# What the build proves: the same source with one thing wrong must be refused, by the check
# of never_falls.lyr (law) or by the build of nits (nits).
# refuse NAME law|nits CHANGED_FILE CODE SED
refuse() (
  at="$dir/$1-$2"
  mkdir "$at" && cp answer.lyr percent.lyr never_falls.lyr readings.lyr nits.lyr "$at"
  sed "$5" "$3" > "$at/$3"
  ! cmp -s "$3" "$at/$3" || { echo "FAIL $1 changes nothing"; exit 1; }
  cd "$at"
  case $2 in
    law)  said=$("$lyr" check --dialect full never_falls.lyr 2>&1) ;;
    nits) said=$("$lyr" build --dialect full nits.lyr --out nits 2>&1) ;;
  esac && { echo "FAIL $1 was not refused"; exit 1; }
  # In one of these files. N31 is called a warning, but nothing is built.
  [[ $said =~ (^|/|$'\n')(answer|percent|never_falls|readings)\.lyr:[0-9]+:[0-9]+\ +(error|warning)\[$4\] ]] ||
    { echo "FAIL $1 was refused with something else: $said"; exit 1; }
)
changes=()
change() { refuse "$@" & changes+=($!); }
# The value is the right one, and from 0 to 100.
change over     nits percent.lyr  N30 's/300 < raised/301 < raised/'
change under    nits percent.lyr  N31 's/200 ≤ raised/199 ≤ raised/'
change top      nits percent.lyr  N30 's/(level, gain, base, whole, 100)/(level, gain, base, whole, 99)/'
change other    nits percent.lyr  N31 's/(level, gain, base, whole, p)$/(0, gain, base, whole, p)/'
# It never falls.
change falls    nits percent.lyr  N31 's/(raised - 200)/(300 - raised)/'
change order    law  never_falls.lyr N30 's/(n ≤ n2) ∧/(n2 ≤ n) ∧/'
change base     law  never_falls.lyr N30 's/ ∧ (b = b2) ∧/ ∧/'
change loose    law  answer.lyr   N30 '/(p = 100) ∨/d'
# Nothing overflows, and the readings are within the limits this needs.
change rise     nits percent.lyr  N31 's/rise \* 8,/rise * 9,/'
change headroom nits percent.lyr  N31 's/(0 < n) ∧ (n ≤ 2147483648)/n ≤ 2147483648/'
change level    nits readings.lyr N31 's/| ok n when n ≤ 4294967295 -> ok n/| ok n -> ok n/'
change reading  nits readings.lyr N31 's/| ok n when n ≤ 2147483648 -> ok n/| ok n -> ok n/'
for pid in "${changes[@]}"; do wait "$pid" || bad=1; done
[ -z "${bad:-}" ] || exit 1
echo "ok: ${#changes[@]} changes refused"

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

cat > "$dir/ioreg" <<STUB
#!/bin/bash
i=\$(( \$(cat "$dir/count" 2> /dev/null || echo 0) + 1 ))
[ \$i -gt $n ] && i=$n
echo \$i > "$dir/count"
cat "$dir/\$i"
exit \$(cat "$dir/\$i.status")
STUB
# ioreg is asked first, so its count says which reading this is.
cat > "$dir/dispsync-headroom" <<STUB
#!/bin/bash
said=\$(cat "$dir/\$(cat "$dir/count").headroom")
[ "\$said" = fails ] && exit 1
echo "\$said"
STUB
chmod +x "$dir/ioreg" "$dir/dispsync-headroom"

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
once() { rm -f "$dir/count"; PATH="$dir:$PATH" ./nits once "$@" || echo "status $?"; }
[ "$(once -10 20)" = "built-in 144.0 nits, monitor 45 %" ] || { echo "FAIL with adjustments"; exit 1; }
[[ $(once 1) == *"go together"*"status 2" && $(once x 0) == *"BRIGHT has no digit"*"status 2" ]] ||
  { echo "FAIL bad adjustments were not refused"; exit 1; }
rm -f "$dir/count"

PATH="$dir:$PATH" ./nits > "$dir/actual" &
pid=$!
# Two readings a second, and more time if the Mac is busy.
for _ in $(seq 120); do [ "$(cat "$dir/count" 2> /dev/null)" = $n ] && break; sleep 0.5; done
sleep 1
kill $pid 2> /dev/null || true
wait $pid 2> /dev/null || true
[ "$(cat "$dir/count")" = $n ] || { echo "FAIL not all readings were asked for"; exit 1; }
diff "$dir/expected" "$dir/actual" && echo "ok: $n readings"
