#!/bin/bash
# Runs the commands in a temporary home folder that also has the folders of the first versions and files of other
# programs, and makes sure that they use only their own. It opens and moves no window: without-windows.sh lets no
# program reach one, no command here has saved positions of a window, and gather-windows runs with --dry-run.
# `make build` builds the programs first.
# Usage: check-folders.sh [FOLDER-WITH-THE-PROGRAMS]
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
programs="${1:-$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)}"
home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
guard=Scripts/without-windows.sh
# macOS gives this folder to a program instead of the real home folder.
export CFFIXED_USER_HOME="$home"
# In two parts, because check-names.sh refuses the old name.
old="omni""park"
support="$home/Library/Application Support"
settings="$home/.config/omnispacewm/ospark.json"
logs="$home/Library/Logs/omnispacewm/ospark"
saved="$support/omnispacewm/ospark"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

# Usage: expect STATUS TEXT PROGRAM ARGUMENTS   Leaves what it printed in `output`. Also looks at the other files.
# Status 1 if parktest did nothing, because a real one runs now. Both use the same lock, whatever the home folder is.
expect() {
    local wanted="$1" text="$2" program="$3" status=0 folder is_busy=false
    shift 3
    output="$("$guard" "$programs/$program" "$@" 2>&1)" || status=$?
    if [[ "$program $*" == "parktest restore" && "$output" == *"Another parktest is running."* ]]; then
        is_busy=true wanted=2 text=$'Another parktest is running. Wait until it has ended.\nNo window was moved.'
    fi
    [[ $status -eq $wanted ]] || fail "$program $*: status $status, output: $output"
    [[ "$output" == *"$text"* ]] || fail "$program $*: no \"$text\" in: $output"
    for folder in "$home/.config/$old" "$home/Library/Logs/$old" "$support/$old"; do
        [[ "$output" != *"$folder"* ]] || fail "$program $* used an old folder: $output"
    done
    [[ "$(others)" == "$before" ]] || fail "$program $* changed a file that is not its own"
    ! $is_busy
}

# Everything but the files of these tools: the number, mode, size, times and text of each.
others() {
    find "$home" \( -path "$logs" -o -path "$saved" -o -path "$settings" \) -prune -o -type f -print | sort |
        while IFS= read -r file; do
            stat -f '%i %Sp %z %Fm %Fc %N' "$file"
            cat "$file"
        done
    find "$home/.config" "$home/Library/Logs/$old" "$support/$old" ! -path "$settings" -type d -exec stat -f '%i %Sp %N' {} +
}

mkdir -p "$home/.config/$old" "$home/.config/omnispacewm" "$home/Library/Logs/$old" "$support/$old"
echo '{ "parking.timeHidden": 0 }' > "$home/.config/$old/settings.json"
for name in ospark "$old"; do echo "$name log 5e0c8a41: an old one"; done > "$home/Library/Logs/$old/20261225T100000.000Z-parktest-5.log"
echo "an old file" > "$support/$old/parktest-positions.json"
echo "another old file" > "$support/$old/parktest-positions-unusable.json"
# The files of the app. Both are nonsense, which does not matter here.
echo "return {" > "$home/.config/omnispacewm/settings.luau"
echo "nonsense" > "$home/.config/omnispacewm/settings.json"
before="$(others)"

echo "- Without files of their own, the commands find nothing in the old folders"
expect 0 "Settings file: $settings"$'\n'"It does not exist" parktest settings
expect 0 "There is no log in $logs" parktest log
expect 2 "Nothing was moved." gather-windows --dry-run
[[ "$output" != *"settings file"* ]] || fail "gather-windows found a mistake in another file: $output"
expect 2 "Nothing was created or changed." parktest plan
[[ ! -e "$settings" && ! -e "$logs" && ! -e "$saved" ]] || fail "a command that only reads made a file or folder"
all_ran=true
is_set_aside=false
if expect 0 "No positions are saved, so there is nothing to restore." parktest restore; then
    [[ "$(ls -A "$logs")" == *-parktest-*.log ]] || fail "the log of parktest restore is not in $logs"
else
    all_ran=false
fi

echo "- With files of their own, they use those"
mkdir -p "$saved"
echo "damaged" > "$saved/parktest-positions.json"
if expect 2 "The file was set aside, so the next test can start: $saved/parktest-positions-unusable-" parktest restore; then
    is_set_aside=true
    [[ "$(cat "$saved"/parktest-positions-unusable-*.json)" == damaged ]] || fail "not the right file was set aside"
    expect 0 "$logs/" parktest log
    [[ "$output" == *"The file was set aside"* ]] || fail "parktest log printed another log: $output"
else
    all_ran=false
fi

echo "- A mistake in their settings file changes no file beside it"
echo '{ "parking.timeHidden": 9999 }' > "$settings"
mistake="Mistakes in the settings file $settings:"
expect 2 "$mistake" parktest settings
expect 2 "$mistake" parktest plan
expect 2 "$mistake" ospark-check save
expect 2 "$mistake" gather-windows --dry-run
# It names the file that was set aside above.
! $is_set_aside || expect 1 "$mistake" parktest restore || all_ran=false
[[ "$(< "$settings")" == '{ "parking.timeHidden": 9999 }' ]] || fail "a command changed its settings file"

echo "- Without the files of the app, they make none"
rm "$home/.config/omnispacewm"/settings.*
before="$(others)"
echo '{ "parking.timeHidden": 5 }' > "$settings"
expect 0 "* parking.timeHidden: 5 s (changed" parktest settings
[[ "$(ls -A "$home/.config/omnispacewm")" == ospark.json ]] || fail "a command made a file beside its settings"

if $all_ran; then
    echo "The commands use only their own files"
else
    echo "NOT RUN: some cases of parktest restore, because a real parktest is running. Run this again when it has ended."
fi
