#!/bin/bash
# Starts dispsync-follow, and puts the monitor's first brightness back if that did not, for
# example since it crashed. The program takes INT and TERM itself. Lyren has no other signals,
# so this sends it TERM for HUP and QUIT as well.
# Usage: follow [--dry-run] [--verbose] [BRIGHT DARK] [NAME]
set -u
for needed in dispsync-follow monitor; do
  command -v $needed > /dev/null || { echo "follow: $needed is not on PATH" >&2; exit 1; }
done

# The program makes this file before the first change.
old=$(mktemp -u "${TMPDIR:-/tmp}/follow.XXXXXX") || exit 1
asked=no
# Without a reader for its output this has to go on too, to put the brightness back.
trap '' PIPE
# In a process group of its own, so that Ctrl-C does not cut a request of its helpers short.
# Bash lets programs in the background ignore INT, and then Lyren refuses to listen.
perl -e 'setpgrp; $SIG{$_} = "DEFAULT" for qw(INT TERM); exec @ARGV' dispsync-follow "$old" $$ "$@" &
program=$!
# Once is enough. After that a signal must not reach the commands that this starts. Before
# this line it ends the script, and the program then stops by itself.
trap 'asked=yes; trap "" INT TERM HUP QUIT; kill -TERM $program' INT TERM HUP QUIT
# A signal ends wait early, even if the program ends right after it. So the status is asked
# for once more at the end, which bash remembers.
while wait $program; kill -0 $program 2> /dev/null; do :; done
wait $program
status=$?
trap '' INT TERM HUP QUIT

# It is there as long as the monitor may have another brightness than at first.
if [ -f "$old" ]; then
  { read -r first; read -r name; } < "$old"
  if [ $asked = no ] || [ $status -gt 1 ]; then echo "follow: the program ended with status $status" >&2; fi
  status=1
  # A helper that outlived the program may still be sending.
  sleep 0.5
  for i in 1 2 3; do
    if monitor set "$first" "$name"; then /bin/rm -f "$old"; break; fi
    sleep 0.5
  done
  if [ -f "$old" ]; then
    echo "FAIL $name may not be at its first brightness. Set it by hand: monitor set $first '$name'" >&2
    /bin/rm -f "$old"
  fi
# The signal came before the program listened, so nothing was changed.
elif [ $asked = yes ] && [ $status = 143 ]; then
  status=0
fi
exit $status
