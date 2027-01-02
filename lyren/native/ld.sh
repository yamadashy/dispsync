#!/bin/sh
# The linker of macOS, which also looks for Apple's private frameworks. Lyren can name a framework
# but not where it is, and DisplayServices is not with the others. The scripts give this to Lyren
# as LYREN_LD.
exec /usr/bin/ld "$@" -F/System/Library/PrivateFrameworks
