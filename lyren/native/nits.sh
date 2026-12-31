#!/bin/bash
# Starts dispsync-nits, and again when that ends with 3. Lyren stops a program after a fixed
# number of steps, so nits ends before that, see nits.lyr.
# A signal that comes while the program is being started can be lost, so until it is gone.
stop() { while kill $! 2> /dev/null; do sleep 0.1; done; exit "$1"; }
trap 'stop 129' HUP
trap 'stop 130' INT
trap 'stop 143' TERM
status=3
while [ $status = 3 ]; do
  # In the background, since bash takes a signal only between commands or in wait.
  dispsync-nits "$@" &
  wait $!
  status=$?
done
exit $status
