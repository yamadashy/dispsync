#!/bin/bash
# Tests nits with a stand-in ioreg on PATH, one canned answer for each reading.
# Usage: ./test.sh PATH_TO_LYR
set -eu
cd "$(dirname "$0")"
lyr=$1
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

$lyr build --dialect full nits.lyr --out nits > /dev/null 2>&1
if refused=$($lyr build --dialect full reject.lyr --out "$dir/reject" 2>&1) ||
  [[ $refused != *"error[N30]"* ]]; then
  echo "FAIL reject.lyr was not refused with N30"; exit 1
fi

n=0
frame() { n=$((n + 1)); printf "$1" > "$dir/$n"; echo "${2:-0}" > "$dir/$n.status"; }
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

cat > "$dir/ioreg" <<STUB
#!/bin/bash
i=\$(( \$(cat "$dir/count" 2> /dev/null || echo 0) + 1 ))
[ \$i -gt $n ] && i=$n
echo \$i > "$dir/count"
cat "$dir/\$i"
exit \$(cat "$dir/\$i.status")
STUB
chmod +x "$dir/ioreg"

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
OUT

PATH="$dir:$PATH" ./nits > "$dir/actual" &
pid=$!
sleep $((n / 2 + 4))
kill $pid 2> /dev/null || true
wait $pid 2> /dev/null || true
[ "$(cat "$dir/count")" = $n ] || { echo "FAIL not all readings were asked for"; exit 1; }
diff "$dir/expected" "$dir/actual" && echo "ok: $n readings, reject.lyr refused with N30"
