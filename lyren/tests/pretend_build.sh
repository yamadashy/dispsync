#!/bin/bash
# Builds sync.lyr with pretend_mac.c in front of the frameworks of macOS, so that it cannot reach a
# monitor or the slider of the built-in display. Usage: tests/pretend_build.sh PATH_TO_LYR OUT [FILE]   with FILE in place of pretend_mac.c
set -euo pipefail
lyr=$(realpath "$1") out=$2 mac=$(realpath "${3-"$(dirname "$0")/pretend_mac.c"}")
cd "$(dirname "$0")/.."
# Lyren keeps what it has built with a linker of this name, so it needs a new one each time.
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT
export MACOSX_DEPLOYMENT_TARGET=13.0  # as Lyren has it
clang -O2 -Wall -Wextra -c "$mac" -o "$dir/mac.o"
printf '#!/bin/bash\nexec "%s" "%s" "$@" -dead_strip_dylibs\n' "$PWD/native/ld.sh" "$dir/mac.o" > "$dir/ld"
chmod +x "$dir/ld"
LYREN_LD=$dir/ld "$lyr" build --dialect full app/sync.lyr --out "$out" > /dev/null
needs=$(nm -u "$out" && otool -L "$out") || { /bin/rm -f "$out"; exit 1; }
if grep -E 'IOAVService|DisplayServices' <<< "$needs"; then
  /bin/rm -f "$out"
  echo "pretend_build: it could reach a real display" >&2
  exit 1
fi
