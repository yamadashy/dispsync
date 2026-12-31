#!/bin/bash
# Starts dispsync-follow, and makes sure that the monitor gets its first brightness back.
# Lyren cannot handle signals. So this takes them, and tells the program to stop by removing
# a file. If the program ends without putting the brightness back, this does it.
# Usage: follow [--dry-run] [--verbose] [BRIGHT DARK] [NAME]
set -u
for needed in dispsync-follow monitor; do
  command -v $needed > /dev/null || { echo "follow: $needed is not on PATH" >&2; exit 1; }
done

asked=no dir=
# Once is enough. After that a signal must not reach the commands that this starts.
stop() { asked=yes; trap '' INT TERM HUP QUIT; [ -z "$dir" ] || /bin/rm -f "$dir/run"; }
# Without a reader for its output this has to go on too, to put the brightness back.
trap '' PIPE
trap stop INT TERM HUP QUIT
dir=$(mktemp -d "${TMPDIR:-/tmp}/follow.XXXXXX") && : > "$dir/run" || exit 1
# The signal may have come before there was the file.
[ $asked = no ] || /bin/rm -f "$dir/run"

# The program and its helpers ignore the signals, so that Ctrl-C does not cut a request short.
# It ends with 3 when the next process has to go on, see follow.lyr. That one is started from
# in here too, since a new process of this script could be ended before it ignores anything.
(
  trap '' INT TERM HUP QUIT PIPE
  status=3
  while [ $status = 3 ]; do dispsync-follow "$dir" $$ "$@"; status=$?; done
  exit $status
) &
program=$!
# A signal ends wait early, even if the program ends right after it. So the status is asked
# for once more at the end, which bash remembers.
while wait $program; kill -0 $program 2> /dev/null; do :; done
wait $program
status=$?
trap '' INT TERM HUP QUIT
# If only the process around the program was killed, the program has to stop too.
/bin/rm -f "$dir/run"
# The signal came before the program was started, so nothing was changed.
if [ $asked = yes ] && [ $status -gt 128 ] && [ ! -f "$dir/began" ]; then status=0; fi

# It is there as long as the monitor may have another brightness than at first.
if [ -f "$dir/old" ]; then
  { read -r old; read -r name; } < "$dir/old"
  if [ $asked = no ] || [ $status -gt 1 ]; then echo "follow: the program ended with status $status" >&2; fi
  status=1
  # A helper that outlived the program may still be sending.
  sleep 0.5
  for i in 1 2 3; do
    if monitor set "$old" "$name"; then /bin/rm -f "$dir/old"; break; fi
    sleep 0.5
  done
  if [ -f "$dir/old" ]; then
    echo "FAIL $name may not be at its first brightness. Set it by hand: monitor set $old '$name'" >&2
  fi
fi
/bin/rm -rf "$dir"
exit $status
