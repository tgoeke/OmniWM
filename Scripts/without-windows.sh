#!/bin/bash
# Runs a program that cannot reach any window or display, whatever it tries: macOS refuses all of its messages
# to other programs, and moving a window needs one. So `make check` is safe even if an option is broken.
# Usage: without-windows.sh PROGRAM ARGUMENTS
exec /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny mach*)' "$@"
