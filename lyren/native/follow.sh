#!/bin/bash
# Starts dispsync-follow, and puts the monitor's first brightness back if that did not, for
# example since it crashed.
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
# So a terminal sends its signals only to this, which passes them on. TERM stands for QUIT too,
# which the program does not know. Once is enough. After that a signal must not reach the
# commands that this starts. Before this line it ends the script, and the program then stops
# by itself.
trap 'asked=yes; trap "" INT TERM HUP QUIT; kill -TERM $program' INT TERM HUP QUIT
# That signal ends the first wait early. Bash remembers the status for the second one.
wait $program
wait $program
status=$?
trap '' INT TERM HUP QUIT

# It is there as long as the monitor may have another brightness than at first.
if [ -f "$old" ]; then
  { read -r first; read -r name; } < "$old"
  trap '/bin/rm -f "$old"' EXIT
  if [ $asked = no ] || [ $status -gt 1 ]; then echo "follow: the program ended with status $status" >&2; fi
  # A helper that outlived the program may still be sending.
  for i in 1 2 3; do
    sleep 0.5
    monitor put-back "$first" "$name" && exit 1
  done
  echo "FAIL $name may not be at its first brightness. Set it by hand: monitor put-back $first '$name'" >&2
  exit 1
fi
# The signal came before the program listened, so nothing was changed.
[ $asked = no ] || [ $status != 143 ] || status=0
exit $status
