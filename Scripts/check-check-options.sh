#!/bin/bash
# Starts omnipark-check with bad arguments only, so it opens no window and saves nothing.
# without-windows.sh makes sure of it, even if the arguments were accepted. `make build` builds it first.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
program="$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)/omnipark-check"

refuses() {
    local status=0 output errors
    output="$(Scripts/without-windows.sh "$program" "$@" 2>/dev/null)" || status=$?
    errors="$(Scripts/without-windows.sh "$program" "$@" 2>&1 >/dev/null)" || true
    if [[ $status -ne 2 || -n "$output" || "$errors" != "omnipark-check: expected "*"Usage:"* ]]; then
        echo "FAILED: omnipark-check $*: status $status, output: $output$errors" >&2
        exit 1
    fi
}

refuses
refuses --no-such-option
refuses rescue --no-such-option
refuses rescue --fullscreen --fullscreen
refuses save compare
refuses compare --fullscreen
refuses many --no-such-option
refuses many --windows
refuses many --windows 3
refuses many --windows 201
refuses many --windows ten
refuses many --windows 50 --windows 100
refuses many --keep-open --keep-open
refuses rescue --keep-open

echo "Bad arguments are refused by omnipark-check"
