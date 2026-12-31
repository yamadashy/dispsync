#!/bin/bash
# Starts dispsync-nits, and again when that ends with 3. Lyren stops a program after a fixed
# number of steps, so nits ends before that, see nits.lyr.
trap 'kill $! 2> /dev/null; exit 129' HUP
trap 'kill $! 2> /dev/null; exit 130' INT
trap 'kill $! 2> /dev/null; exit 143' TERM
status=3
while [ $status = 3 ]; do
  # In the background, since bash takes a signal only between commands or in wait.
  dispsync-nits "$@" &
  wait $!
  status=$?
done
exit $status
