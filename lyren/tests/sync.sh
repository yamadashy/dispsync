#!/bin/bash
# Tests sync as a whole, with a Mac that pretend_mac.c plays. scripts/lyren-build.sh has to run first.
# Usage: tests/sync.sh PATH_TO_LYR [NAME...]   with names only these runs
set -euo pipefail
lyr=$(realpath "$1")
shift
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

# All that the real program takes from macOS. So it can start no command and open no file, and of
# what can change a display it has only IOAVServiceWriteI2C and DisplayServicesSetBrightness.
known="_CC_SHA256 _CFDictionaryGetTypeID _CFDictionaryGetValue _CFGetTypeID _CFNumberGetTypeID _CFNumberGetValue
_CFRelease _CFStringCreateWithCString _CFStringGetCString _CFStringGetTypeID _CGDisplayIsBuiltin _CGDisplayIsOnline
_CGGetOnlineDisplayList _CoreDisplay_Display_GetCurrentHeadroom _DisplayServicesGetBrightness
_DisplayServicesSetBrightness _IOAVServiceCreateWithService _IOAVServiceReadI2C
_IOAVServiceWriteI2C _IOIteratorNext _IOObjectRelease _IORegistryEntryCopyPath _IORegistryEntryCreateCFProperty
_IOServiceGetMatchingServices _IOServiceMatching ___error __exit _alarm _bcopy _clock_gettime _dprintf _free
_getppid _getprogname _getrlimit _malloc _memcpy _mmap _mprotect _poll _read _sigaction _signal _strlcpy _usleep _write"
diff <(tr ' ' '\n' <<< "$known") <(nm -u bin/dispsync-sync | tr -d ' ' | LC_ALL=C sort) ||
  { echo "FAIL dispsync-sync takes something else from macOS"; exit 1; }

tests/pretend_build.sh "$lyr" "$dir/program"
tests/sync.py "$dir/program" "$@"
