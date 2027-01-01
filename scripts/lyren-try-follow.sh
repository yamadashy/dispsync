#!/bin/bash
# Tries "follow" on the real Dell for about 30 seconds, and shows and logs what it reads and
# sends. Then it stops it, and checks that the monitor has its old brightness again.
# CHANGES the brightness meanwhile. Move the brightness of the built-in display to see it follow.
# Quit the Dispsync app first, since it writes to the monitor too. This does not quit it.
# If anything fails, or this is interrupted or terminated, the old brightness is set again.
# Only kill -9, a crash or a power cut can prevent that, so it prints the command to do it by hand.
# Usage: scripts/lyren-try-follow.sh PATH_TO_LYR [SECONDS]
set -euo pipefail
[ $# = 1 ] || [ $# = 2 ] || { echo "usage: scripts/lyren-try-follow.sh PATH_TO_LYR [SECONDS]" >&2; exit 2; }
seconds=${2:-30}
[[ $seconds =~ ^[1-9][0-9]{0,3}$ ]] || { echo "SECONDS is a whole number up to 9999" >&2; exit 2; }

# The status 1 says that there is none. Any other one says that pgrep did not work. follow
# checks this itself once more.
status=0
pgrep -x dispsync > /dev/null || status=$?
case $status in
  1) ;;
  0) echo "Dispsync is running, and it would write to the monitor too. Quit it first. Nothing was changed." >&2; exit 1 ;;
  *) echo "pgrep failed, so it is not known whether Dispsync runs. Nothing was changed." >&2; exit 1 ;;
esac

"$(dirname "$0")/lyren-build.sh" "$1" > /dev/null
cd "$(dirname "$0")/.."
export PATH="$PWD/lyren/bin:$PATH"

# Reads the monitor with this part of its name into name, now and max.
look() {
  local said
  said=$(monitor "$1" 2>&1) || { echo "$said"; return 1; }
  [[ $said =~ ^(.*):\ brightness\ ([0-9]+)\ of\ ([0-9]+)$ ]] || { echo "not understood: $said"; return 1; }
  name=${BASH_REMATCH[1]} now=${BASH_REMATCH[2]} max=${BASH_REMATCH[3]}
}

follow=
finish() {
  local status=$? ended=0
  # follow and its log go on until the old brightness is back.
  trap '' INT TERM HUP
  trap - EXIT
  set +e
  if [ -n "$follow" ]; then
    # One that comes while follow is being started can be lost, so until it is gone.
    while kill -TERM "$follow" 2> /dev/null; do sleep 0.2; done
    wait "$follow" || ended=$?
    [ $status != 0 ] || status=$ended
    sleep 0.2
    for i in 1 2 3; do
      if look "$name"; then
        if [ "$now" = "$old" ]; then
          echo "$name: brightness $now of $max. The old brightness is back."
          [ $status != 0 ] || echo "ok: $(grep -c " set $name from " "$log") changes in $seconds s. The log is $log"
          exit $status
        fi
        echo "$name is at $now, and not at $old. Setting $old again."
        [ $status != 0 ] || status=1
      fi
      monitor put-back "$old" "$name"
      sleep 0.5
    done
    [ $status != 0 ] || status=1
    if look "$name" && [ "$now" = "$old" ]; then echo "The old brightness is back."; exit $status; fi
    echo "FAIL $name may not be at its old brightness. Set it by hand: $by_hand"
  fi
  exit $status
}
# Without a reader for its output this has to go on, so that it can set the old value.
trap '' PIPE
trap finish EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

look dell || exit 1
old=$now
log=$(mktemp "${TMPDIR:-/tmp}/lyren-try-follow.XXXXXX")
by_hand="cd '$PWD' && PATH=\"\$PWD/lyren/bin:\$PATH\" lyren/bin/monitor put-back $old '$name'"
echo "$name: brightness $old of $max. Following the built-in display for $seconds s."
echo "By hand, if this gets killed: $by_hand"

# In the background bash makes it ignore INT, so finish stops it with TERM.
follow --verbose "$name" > >(trap '' INT TERM HUP; exec tee "$log") 2>&1 &
follow=$!
end=$((SECONDS + seconds))
while [ $SECONDS -lt $end ]; do
  kill -0 $follow 2> /dev/null || { echo "follow ended by itself."; exit 1; }
  sleep 0.5
done
