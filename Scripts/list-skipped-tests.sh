#!/bin/bash
# Lists the tests that did not run on GitHub, each with its reason.
# Usage: list-skipped-tests.sh FILE-WITH-THE-OUTPUT-OF-MAKE-CHECK
set -euo pipefail
log="$1"

count() { grep -cE "$1" "$log" 2> /dev/null || true; }
# One of each for every group of tests.
started="$(count '^[^ ]+ Test run started\.')"
ended="$(count '^[^ ]+ Test run with ')"
# Swift prints: ➜ Test name() skipped: "reason"
skipped="$(sed -nE 's/^[^ ]+ (Test|Suite) (.+) skipped: "(.*)"$/- `\2`: \3/p' "$log" 2> /dev/null | sort || true)"

echo "Tests that did not run here:"
echo
[[ -z "$skipped" ]] || echo "$skipped"
if [[ ${started:-0} -eq 0 || $started -ne $ended ]]; then
    echo "- The tests did not run to the end, so this list is not complete."
elif [[ -z "$skipped" ]]; then
    # One test is always skipped on GitHub, so this script cannot read the output any more.
    echo "FAILED: no skipped test was found, although one always is on GitHub"
    exit 1
fi
echo
echo "Never part of \`make check\`, because they open and move real windows: \`make live-check\`, \`omnipark-check rescue\` and \`omnipark-check many\`."
