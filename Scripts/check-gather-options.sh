#!/bin/bash
# Starts gather-windows with bad options only, so it reads and moves no window.
# without-windows.sh makes sure of it, even if the arguments were accepted. `make build` builds it first.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
program="$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)/gather-windows"

refuses() {
    local bad="$1" status=0 output errors
    shift
    output="$(Scripts/without-windows.sh "$program" "$@" 2>/dev/null)" || status=$?
    errors="$(Scripts/without-windows.sh "$program" "$@" 2>&1 >/dev/null)" || true
    if [[ $status -ne 2 || -n "$output" || "$errors" != "gather-windows: unknown option $bad"*"Usage:"* ]]; then
        echo "FAILED: gather-windows $*: status $status, output: $output$errors" >&2
        exit 1
    fi
}

refuses --no-such-option --no-such-option
refuses --no-such-option --all --force --no-such-option
refuses stray --dry-run stray

echo "Bad options are refused by gather-windows"
