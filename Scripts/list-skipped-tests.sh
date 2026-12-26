#!/bin/bash
# Lists the tests that did not run on GitHub, each with its reason. Exit status 1 if the list is not complete.
# Usage: list-skipped-tests.sh FILE-WITH-THE-OUTPUT-OF-MAKE-CHECK
set -euo pipefail
log="$1"
status=0

find_lines() { grep -E "$1" "$log" 2> /dev/null || true; }
count() { find_lines "$1" | wc -l; }

# The only form that can be listed: ➜ Test name() skipped: "reason"
known='^[^ ]+ (Test|Suite) (.+) skipped: "(.+)"$'
# Every form in which Swift says that something did not run, also with XCTest.
any='^➜ |^[^ ]+ (Test|Suite) .+ (skipped(\.|:)|was cancelled )|^Test Case .+ skipped '
listed="$(find_lines "$known" | sed -E "s/$known/- \`\\2\`: \\3/" | sort)"
unlisted="$(find_lines "$any" | grep -vE "$known" || true)"
# One of each for every group of tests.
started="$(count '^[^ ]+ Test run started\.')"
ended="$(count '^[^ ]+ Test run with [0-9]+ tests? in [0-9]+ suites? (passed|failed) after [0-9.]+ seconds( with .+)?\.$')"
# Always skipped on GitHub. Without it, this script cannot read the output any more.
example='- `skippedOnGitHubToShowThatTheListWorks()`: '

echo "Tests that did not run here:"
echo
[[ -z "$listed" ]] || echo "$listed"
if [[ -n "$unlisted" ]]; then
    echo "FAILED: these were skipped without a reason that can be listed:"
    echo "$unlisted"
    status=1
fi
if [[ $started -eq 0 || $started -ne $ended ]]; then
    echo "FAILED: the tests did not run to the end, so this list is not complete"
    status=1
elif [[ $'\n'"$listed" != *$'\n'"$example"* ]]; then
    echo "FAILED: the test that is always skipped on GitHub is not in this list"
    status=1
fi
echo
echo "Never part of \`make check\`, because they open and move real windows: \`make live-check\`, \`omnipark-check rescue\` and \`omnipark-check many\`."
exit $status
