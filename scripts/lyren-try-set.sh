#!/bin/bash
# Tries "monitor set" on the real Dell: sets its brightness 5 lower (5 higher if that would be
# below 0) and then back, and reads it after each step. Changes nothing else.
# Quit the Dispsync app first, since it writes to the monitor too. This does not quit it.
# If anything fails, or this is interrupted or terminated, the old brightness is set again.
# Only kill -9, a crash or a power cut can prevent that, so it prints the command to do it by hand.
# Usage: scripts/lyren-try-set.sh PATH_TO_LYR
set -euo pipefail
[ $# = 1 ] || { echo "usage: scripts/lyren-try-set.sh PATH_TO_LYR" >&2; exit 2; }

# The status 1 says that there is none. Any other one says that pgrep did not work. The
# command-line tool has the same name, and must not run now either.
app_is_off() {
  local status=0
  pgrep -x dispsync > /dev/null || status=$?
  case $status in
    1) ;;
    0) echo "Dispsync is running, and it would write to the monitor too. Quit it first. Nothing was changed." >&2; exit 1 ;;
    *) echo "pgrep failed, so it is not known whether Dispsync runs. Nothing was changed." >&2; exit 1 ;;
  esac
}

app_is_off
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

# Sets the brightness, and reads it once more with a new process.
change() {
  local said how=set
  [ "$1" != "$old" ] || how=put-back
  said=$(monitor $how "$1" "$name" 2>&1) || { echo "$said"; return 1; }
  echo "$said"
  look "$name" || return 1
  echo "$name: brightness $now of $max"
  [ "$now" = "$1" ] || { echo "It should be $1."; return 1; }
}

changed=no
finish() {
  local status=$?
  trap '' INT TERM HUP
  trap - EXIT
  set +e
  if [ $changed = yes ]; then
    [ $status != 0 ] || status=1
    echo "Stopped before the end. Setting $old again."
    for i in 1 2 3; do
      if change "$old"; then echo "The old brightness is back."; exit "$status"; fi
      sleep 0.5
    done
    echo "FAIL $name may not be at its old brightness. Set it by hand: $by_hand"
  fi
  exit "$status"
}
# Without a reader for its output this has to go on, so that it can set the old value.
trap '' PIPE
trap finish EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

look dell || exit 1
old=$now
[ "$old" -le "$max" ] || { echo "$name reports a brightness of $old, above its maximum of $max. That could not be put back. Nothing was changed." >&2; exit 1; }
if [ "$old" -ge 5 ]; then new=$((old - 5)); else new=$((old + 5)); fi
by_hand="cd '$PWD' && PATH=\"\$PWD/lyren/bin:\$PATH\" lyren/bin/monitor put-back $old '$name'"
echo "$name: brightness $old of $max. Trying $new, and then $old again."
echo "By hand, if this gets killed: $by_hand"

app_is_off
changed=yes
change "$new"
sleep 2  # long enough to see it
change "$old"
changed=no
echo "ok: $name went from $old to $new and back"
