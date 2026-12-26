#!/bin/bash
# Starts the programs with settings files in a temporary home folder. It opens and moves no window:
# parktest only lists, omnipark-check is refused, and gather-windows runs with --dry-run. Even if that option
# were broken, without-windows.sh lets no program reach a window. So gather-windows always says that it needs
# the permission, which it finds out after it has read the options and before it says what is wrong with the file.
# `make build` builds them first.
# Usage: check-settings.sh [FOLDER-WITH-THE-PROGRAMS]
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
programs="${1:-$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)}"
home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
guard=Scripts/without-windows.sh
# macOS gives this folder to a program instead of the real home folder.
export CFFIXED_USER_HOME="$home"
file="$home/.config/omnipark/settings.json"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

refused="needs permission to control other applications"
# Usage: expect STATUS TEXT PROGRAM ARGUMENTS   Leaves what it printed in `output`.
expect() {
    local wanted="$1" text="$2" program="$3" status=0
    shift 3
    output="$("$guard" "$programs/$program" "$@" 2>&1)" || status=$?
    [[ $status -eq $wanted ]] || fail "$program $*: status $status, output: $output"
    [[ "$output" == *"$text"* ]] || fail "$program $*: no \"$text\" in: $output"
}

# Also proves that the owner's own file is not used below.
expect 0 "Settings file: $file" parktest settings
expect 0 "It does not exist" parktest settings
[[ -z "$(ls -A "$home")" ]] || fail "a file was created"

mkdir -p "$(dirname "$file")"
echo '{ "parking.timeHidden": 5 }' > "$file"
expect 0 "* parking.timeHidden: 5 s (changed, default 20 s" parktest settings

echo '{ "parking.timeHidden": 0 }' > "$file"
mistake="parking.timeHidden must be a number of seconds from 1 to 3600, not 0"
expect 2 "$mistake" parktest settings
expect 2 "  parking.timeHidden: 20 s (default" parktest settings
expect 2 "$mistake" parktest plan
expect 2 "No window was moved and no display was created." parktest plan
expect 2 "$mistake" omnipark-check save

# The rescue goes on as far as it can.
expect 2 "The defaults were used." gather-windows --dry-run
[[ "$output" == *"$mistake"*"The defaults were used."* ]] || fail "gather-windows did not name the mistake"
[[ "$output" == *"$refused"*"Nothing was moved."* ]] || fail "gather-windows did not go on: $output"

# Nor does a message that nobody reads, however long it is. The command ends by itself after 9.5 seconds.
awk 'BEGIN { printf "{"; for (i = 0; i < 9000; i++) printf "%s\"n%d\":1", i ? "," : "", i; print "}" }' > "$file"
mkfifo "$home/unread"
exec 3<> "$home/unread"
"$guard" "$programs/gather-windows" --dry-run >&3 2>&3 &
rescue=$!
for ((tenth = 0; tenth < 200; tenth++)); do
    kill -0 "$rescue" 2> /dev/null || break
    sleep 0.1
done
if kill -0 "$rescue" 2> /dev/null; then
    kill -9 "$rescue"
    fail "gather-windows never ended, because nobody read its output"
fi
status=0
wait "$rescue" || status=$?
[[ $status == 2 ]] || fail "gather-windows, whose output nobody read: status $status"
# The end that can write is closed before reading, or this would wait forever if nothing was written.
exec 4< "$home/unread" 3>&-
output="$(dd bs=8192 count=1 <&4 2> /dev/null)"
exec 4<&-
# The result comes first.
result="${output%%Mistakes in the settings file*}"
[[ "$output" == *"Mistakes in the settings file"* ]] || fail "gather-windows did not name the mistakes: $output"
[[ "$result" == *"Nothing was moved."* ]] || fail "gather-windows gave no result first"
[[ "$result" != *"macOS did not answer"* ]] || fail "gather-windows did not go on"

# Programs that a tool starts get its settings, and do not look at the file, which is bad here. Exit status 2
# comes from the option, so no window opens.
export OMNIPARK_SETTINGS='{"testApps.longestRun":4000}'
expect 2 "$refused" gather-windows --dry-run
[[ "$output" != *"settings file"* ]] || fail "gather-windows read the file and not the settings that it was given"
app=".build/test-apps/Omnipark Test Windows.app/Contents/MacOS/omnipark-test-windows"
output="$("$guard" "$app" --close-after 86401 2>&1)" && fail "a bad option was accepted"
[[ "$output" == *"from 1 to 4000"* ]] || fail "a test application did not use the settings that it was given: $output"
expect 0 "* testApps.longestRun: 4000 s (changed" parktest settings
unset OMNIPARK_SETTINGS

echo "The settings file is used, and a bad one does not stop a rescue"
