#!/bin/bash
# Starts parktest with bad arguments only, so it creates no display and moves no window.
# without-windows.sh makes sure of it, even if the arguments were accepted. `make build` builds it first.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
program="$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)/parktest"

refuses() {
    local expected="$1" status=0 output errors
    shift
    output="$(Scripts/without-windows.sh "$program" "$@" 2>/dev/null)" || status=$?
    errors="$(Scripts/without-windows.sh "$program" "$@" 2>&1 >/dev/null)" || true
    if [[ $status -ne 2 || -n "$output" || "$errors" != "parktest: $expected"*"Usage:"* ]]; then
        echo "FAILED: parktest $*: status $status, output: $output$errors" >&2
        exit 1
    fi
}

refuses "expected plan, own, apps, fights-back, reopens, restore, settings or log"
refuses "unknown command --no-such-option" --no-such-option
refuses "unknown option --no-such-option" plan --no-such-option
refuses "unknown option --put-back" plan --put-back
refuses "unknown option --no-such-option" own --put-back --no-such-option
refuses "unknown option --apps" fights-back --apps Notes
refuses "unknown option --no-such-option" fights-back --put-back --no-such-option
refuses "unknown option --no-such-option" reopens --no-such-option
refuses "--hold must be followed" own --hold
refuses "--hold must be followed" apps --apps Notes --hold 61
refuses "unknown option --hold" reopens --hold 10
refuses "unknown option --put-back" restore --put-back
refuses "unknown option --hold" settings --hold 10
refuses "unknown option --put-back" log --put-back
refuses "apps needs --all" apps
refuses "apps needs --all" apps --put-back --apps ""
refuses "unknown option --all" apps --apps Notes --all
refuses "unknown option --all" own --all

echo "Bad arguments are refused by parktest"
