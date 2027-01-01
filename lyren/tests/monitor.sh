#!/bin/bash
# Tests monitor with stand-ins for ioreg and dispsync-ddc on PATH, and ddc.c with a pretended
# IOKit. Needs no monitor and asks none. scripts/lyren-build.sh has to run first.
set -euo pipefail
cd "$(dirname "$0")/../bin"
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

cc -O2 -Wall -Wextra ../tests/ddc_helper.c -o "$dir/helper_test" -framework CoreFoundation
"$dir/helper_test" > /dev/null

good=6e88020010000064004b8b00
bad=6e88020010000064004b8c00       # the checksum
null=6e80be000000000000000000
unsupported=6e88020110000064004b8a00
above=6e880200100000640065a500     # 101 of 100

cat > "$dir/ioreg" <<STUB
#!/bin/bash
[ "\$*" = "-w 2000 -rc IOMobileFramebufferShim" ] || exit 9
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
usage=$'\nusage: monitor [NAME]\n       monitor set VALUE [NAME]\n       monitor put-back VALUE [NAME]\n       monitor would-set VALUE [NAME]'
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
too_bright="monitor: DELL U2723QX reports a brightness of 101, above its maximum of 100. That could not be put back, so nothing was changed"
try "a monitor above its maximum" 0 "DELL U2723QX: brightness 101 of 100" 1 "0 $above"
try "a set of a monitor above its maximum" 1 "$too_bright" 1 "0 $above" set 50
try "the same with a value above the maximum" 1 "$too_bright" 1 "0 $above" set 101 dell
try "the same as a dry run" 1 "$too_bright" 1 "0 $above" would-set 50
try "a monitor above its maximum is not put back there" 1 "monitor: DELL U2723QX goes up to 100, so 101 is not possible" 1 "0 $above" put-back 101
sets="dispext0 84031000329a 0064"
try "a monitor above its maximum is put back" 0 "DELL U2723QX: brightness set from 101 to 50 of 100" 3 "0 $above,0,0 $at50" put-back 50
try "the same with a name" 0 "DELL U2723QX: brightness set from 101 to 50 of 100" 3 "0 $above,0,0 $at50" put-back 50 dell
sets=
try "a put-back without a value" 2 "monitor: put-back needs a VALUE$usage" 0 "0 $good" put-back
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

echo "$n runs of monitor"
