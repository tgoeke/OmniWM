#!/bin/bash
# Starts each test application with bad options only, so no window opens.
# without-windows.sh makes sure of it, even if they were accepted.
# Usage: check-bad-options.sh FOLDER-WITH-THE-APPLICATIONS
set -euo pipefail
apps="$1"
guard="$(dirname "$0")/without-windows.sh"
failed=0

refuses() {
    local word="$1" expected="$2" status=0 output
    shift 2
    local lower program
    lower="$(printf '%s' "$word" | tr '[:upper:]' '[:lower:]')"
    program="$apps/Omnipark Test $word.app/Contents/MacOS/omnipark-test-$lower"
    output="$("$guard" "$program" "$@" 2>&1)" || status=$?
    if [[ $status -ne 2 || "$output" != "Omnipark Test $word: $expected"* ]]; then
        echo "FAILED: Test $word $*: status $status, output: $output" >&2
        failed=1
    fi
}

for word in Windows Frozen Fighter Reopener; do
    refuses "$word" "unknown option --no-such-option" --no-such-option
    refuses "$word" "--frame must be" --frame 0,0,10,10
    # More than any setting allows, so that no window can open.
    refuses "$word" "--close-after must be" --close-after 86401
done
refuses Windows "--state must be" --state sideways
refuses Windows "--count must be" --count 0
refuses Windows "--count must be" --count 101
refuses Windows "--count works only with" --count 2 --state minimized
refuses Fighter "unknown option --count" --count 2
refuses Frozen "--freeze must be" --freeze 0
refuses Frozen "--freeze must be" --freeze 61
refuses Frozen "--freeze is required"
refuses Fighter "unknown option --freeze" --freeze 5

# Nobody reads the output here. That must not kill the application with SIGPIPE (status 141).
status=0
(sleep 0.5; exec "$guard" "$apps/Omnipark Test Windows.app/Contents/MacOS/omnipark-test-windows" --no-such-option) 2>&1 \
    | true || status=$?
if [[ $status -ne 2 ]]; then
    echo "FAILED: Test Windows with closed output: status $status" >&2
    failed=1
fi

[[ $failed -eq 0 ]] && echo "Bad options are refused by all four applications"
exit $failed
