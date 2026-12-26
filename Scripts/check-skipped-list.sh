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
    printf '%s\n' "◇ Test run started." "$example" "$@" "✔ Test run with 3 tests in 1 suite passed after 0.001 seconds." > "$folder/log"
    judge "$name" "$wanted" "$text"
}

judge() {
    local status=0 output
    output="$(Scripts/list-skipped-tests.sh "$folder/log")" || status=$?
    [[ $status -eq $2 ]] || fail "$1: status $status"
    [[ "$output" == *"$3"* ]] || fail "$1: not the expected text"
}

example='➜ Test skippedOnGitHubToShowThatTheListWorks() skipped: "It shows that this list works"'
good='➜ Test one() skipped: "It needs a display"'
without="without a reason that can be listed"
expect "a reason" 0 '- `one()`: It needs a display' "$good"
expect "arguments" 0 '- `one(_:)`: It needs a display' '➜ Test one(_:) skipped: "It needs a display"'
expect "a name in words" 0 '- `"One test"`: It needs a display' '➜ Test "One test" skipped: "It needs a display"'
expect "a suite" 0 '- `Some`: It needs a display' '➜ Suite Some skipped: "It needs a display"'
expect "no reason" 1 "$without" "$good" "➜ Test two() skipped."
expect "a suite without a reason" 1 "$without" "$good" "➜ Suite Some skipped."
expect "a reason of two lines" 1 "$without" "$good" '➜ Test two() skipped: "first' 'second"'
expect "cancelled" 1 "$without" "$good" "➜ Test two() was cancelled after 0.001 seconds."
expect "cancelled with a reason" 1 "$without" "$good" '➜ Test two() was cancelled after 0.001 seconds: "why"'
expect "XCTest" 1 "$without" "$good" "Test Case '-[Some.Tests two]' skipped (0.001 seconds)."
expect "a group that did not end" 1 "did not run to the end" "$good" "◇ Test run started."
expect "a group with failures" 0 '- `one()`' "$good" "◇ Test run started." \
    "✘ Test run with 1 test in 1 suite failed after 0.001 seconds with 2 issues."
for end in "✔ Test run with " "✔ Test run with 3 tests in 1 suite passed after 0.0"; do
    printf '%s\n' "◇ Test run started." "$example" "$good" "$end" > "$folder/log"
    judge "a last line that was cut off" 1 "did not run to the end"
done
printf '%s\n' "◇ Test run started." "$good" "✔ Test run with 3 tests in 1 suite passed after 0.001 seconds." > "$folder/log"
judge "another skipped test" 1 "always skipped on GitHub is not in this list"
echo "error: Build failed" > "$folder/log"
judge "no tests" 1 "did not run to the end"
rm "$folder/log"
judge "no log" 1 "did not run to the end"

# A single cancelled case leaves nothing in the log, and another condition could skip a test on your own Mac.
# So everything is refused after @Test and @Suite that is not one of these forms.
# The loop is for signal sources. It cannot cancel a test, because that needs `try` inside the braces.
allowed='for source in sources \{ source\.cancel\(\) \}|@(Test|Suite)( *$| +[^ (]|\(arguments:|\(\.timeLimit\(\.minutes\([0-9]+\)\)(\)|, arguments:)|\(\.disabled\(if: isGitHubRunner\(\), "[^"]+"\)\))'
# Whole words, wherever they are, because Swift can divide a call over several lines.
refused='@ *([A-Za-z]+\.)?(Test|Suite)([^A-Za-z0-9_]|$)|(^|[^A-Za-z0-9_])(cancel|disabled|enabled|XCTSkip[A-Za-z]*|ConditionTrait|isGitHubRunner)([^A-Za-z0-9_]|$)'
# Only the function's own files may use its name in another way. Elsewhere a test could return early with it.
own='/^Tests\/GitHubRunner(Tests)?\/GitHubRunner(Tests)?\.swift:/s/isGitHubRunner//g'
other_ways() {
    { grep -rnE "$refused" --include='*.swift' "$1" || true; } | sed -E -e "s/$allowed//g" -e "$own" | { grep -E "$refused" || true; }
}
for code in 'try Test.cancel("x")' 'try Test.Case.cancel("x")' 'throw XCTSkip("x")' '@Test(.enabled(if: x)) func a() {}' \
    '@Test(.disabled()) func a() {}' '@Test(.disabled("x")) func a() {}' '@Test(.disabled(if: x, "y")) func a() {}' \
    '@Test(.disabled(if: isGitHubRunner())) func a() {}' '@Test(.disabled { !isGitHubRunner() }) func a() {}' \
    '@Test(.enabled { isGitHubRunner() }) func a() {}' '@Test(.disabled("x") { true }) func a() {}' \
    '@Suite(.disabled { true }) struct A {}' '@Test(.timeLimit(.minutes(1)), .disabled { true }) func a() {}' \
    '@Test(only) func a() {}' '@Test("A name", only) func a() {}' '@Testing.Test(only) func a() {}' '@Test(' \
    'let only = ConditionTrait.disabled { true }' $'try Test\n    .cancel("x")' $'try Test.\n    cancel("x")' \
    $'@Test(\n    .disabled { true })' $'@Test\nfunc a() throws { try Test.cancel() }' \
    $'let source = Test.self\nif n == 2 { try source.cancel() }' 'source.cancel()' \
    'for source in sources { try source.cancel() }' $'try\n    source.cancel()' \
    '@Test func a() { if isGitHubRunner() { return } }' '@Test(arguments: isGitHubRunner() ? [] : [1]) func a(_ n: Int) {}'; do
    echo "$code" > "$folder/code.swift"
    [[ -n "$(other_ways "$folder")" ]] || fail "not refused: $code"
done
for code in '@Test func a() {}' '@MainActor @Suite final class A {' '@Test(arguments: [1, 2]) func a(_ n: Int) {}' \
    '@Test(.timeLimit(.minutes(1))) func a() {}' '@Test(.timeLimit(.minutes(1)), arguments: [' \
    '@Test(.disabled(if: isGitHubRunner(), "x")) func a() {}' 'for source in sources { source.cancel() }' \
    '@testable import A' $'@Test\nfunc a() {}' $'@Suite  \nstruct A {}' 'rules.cancelReturn()'; do
    echo "$code" > "$folder/code.swift"
    [[ -z "$(other_ways "$folder")" ]] || fail "refused: $code"
done
found="$(other_ways Tests)"
[[ -z "$found" ]] || fail "this way to choose or skip tests is not allowed. See docs/testing.md: $found"

echo "Every skipped test is listed with its reason"
