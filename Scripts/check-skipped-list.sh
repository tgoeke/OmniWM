#!/bin/bash
# Tries list-skipped-tests.sh with invented logs, and makes sure that the tests are skipped in one way only.
# It prints no line of a log, because list-skipped-tests.sh reads the output of `make check`.
set -euo pipefail
cd "$(dirname "$0")/.."
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

# Usage: expect NAME STATUS TEXT LINE...   Each line is added to the log of a run that is complete.
expect() {
    local name="$1" wanted="$2" text="$3"
    shift 3
    printf '%s\n' "◇ Test run started." "$@" "✔ Test run with 3 tests in 1 suite passed after 0.001 seconds." > "$folder/log"
    judge "$name" "$wanted" "$text"
}

judge() {
    local status=0 output
    output="$(Scripts/list-skipped-tests.sh "$folder/log")" || status=$?
    [[ $status -eq $2 ]] || fail "$1: status $status"
    [[ "$output" == *"$3"* ]] || fail "$1: not the expected text"
}

good='➜ Test one() skipped: "It needs a display"'
without="without a reason that can be listed"
expect "a reason" 0 '- `one()`: It needs a display' "$good"
expect "arguments" 0 '- `one(_:)`: It needs a display' '➜ Test one(_:) skipped: "It needs a display"'
expect "a name in words" 0 '- `"One test"`: It needs a display' '➜ Test "One test" skipped: "It needs a display"'
expect "a suite" 0 '- `Some`: It needs a display' '➜ Suite Some skipped: "It needs a display"'
expect "no skipped test" 1 "no skipped test was found" "✔ Test one() passed after 0.001 seconds."
expect "no reason" 1 "$without" "$good" "➜ Test two() skipped."
expect "a suite without a reason" 1 "$without" "$good" "➜ Suite Some skipped."
expect "a reason of two lines" 1 "$without" "$good" '➜ Test two() skipped: "first' 'second"'
expect "cancelled" 1 "$without" "$good" "➜ Test two() was cancelled after 0.001 seconds."
expect "cancelled with a reason" 1 "$without" "$good" '➜ Test two() was cancelled after 0.001 seconds: "why"'
expect "XCTest" 1 "$without" "$good" "Test Case '-[Some.Tests two]' skipped (0.001 seconds)."
expect "a group that did not end" 1 "did not run to the end" "$good" "◇ Test run started."
echo "error: Build failed" > "$folder/log"
judge "no tests" 1 "did not run to the end"
rm "$folder/log"
judge "no log" 1 "did not run to the end"

# A single cancelled case leaves nothing in the log, and any other condition could skip a test on your own Mac.
other_ways() {
    grep -rnE 'Test\.cancel|XCTSkip|\.enabled\(|\.disabled\(' --include='*.swift' "$1" \
        | grep -vE '\.disabled\(if: isGitHubRunner\(\), "[^"]+"\)' || true
}
for code in 'try Test.cancel("x")' 'throw XCTSkip("x")' '@Test(.enabled(if: x))' '@Test(.disabled())' \
    '@Test(.disabled("x"))' '@Test(.disabled(if: x, "y"))' '@Test(.disabled(if: isGitHubRunner()))'; do
    echo "$code" > "$folder/code.swift"
    [[ -n "$(other_ways "$folder")" ]] || fail "not refused: $code"
done
echo '@Test(.disabled(if: isGitHubRunner(), "x"))' > "$folder/code.swift"
[[ -z "$(other_ways "$folder")" ]] || fail "the right way was refused"
found="$(other_ways Tests)"
[[ -z "$found" ]] || fail "a test may be skipped only with .disabled(if: isGitHubRunner(), \"one line\"): $found"

echo "Every skipped test is listed with its reason"
