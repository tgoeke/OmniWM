#!/bin/sh
# Starts a program and waits until its own standard input is closed. That also happens if the program that
# started this script ends for any reason. The script then ends, which the test applications notice.
# Usage: start-and-wait.sh PROGRAM ARGUMENTS
"$@" &
# Then a reader of its output notices when the program ends.
exec >&-
read -r _
