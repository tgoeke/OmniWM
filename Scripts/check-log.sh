#!/bin/bash
# Runs `parktest log` in a temporary home folder, and makes sure that a dry run leaves no log. It moves no window:
# without-windows.sh lets no program reach one. `make build` builds the programs first.
# Usage: check-log.sh [FOLDER-WITH-THE-PROGRAMS]
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
programs="${1:-$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)}"
home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
guard=Scripts/without-windows.sh
# macOS gives this folder to a program instead of the real home folder.
export CFFIXED_USER_HOME="$home"
logs="$home/Library/Logs/omnispacewm/ospark"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

[[ "$("$guard" "$programs/parktest" log)" == "There is no log in $logs" ]] || fail "parktest log without a log"
status=0
output="$("$guard" "$programs/gather-windows" --dry-run 2>&1)" || status=$?
[[ $status == 2 && "$output" == *"needs permission to control other applications"*"Nothing was moved."* ]] || fail "the dry run: status $status, $output"
[[ -z "$(ls -A "$home")" ]] || fail "a file was created"

mkdir -p "$logs" "$home/.config/omnispacewm"
marker="ospark log 5e0c8a41: "
echo "${marker}the older one" > "$logs/20261225T100000.000Z-parktest-5.log"
echo "${marker}the last one" > "$logs/20261225T100001.000Z-gather-windows-4.log"
echo "a file of the owner" > "$logs/20261225T100002.000Z-parktest-6.log"
echo "not a log" > "$logs/zzz.log"
# A mistake in the settings does not matter here.
echo "nonsense" > "$home/.config/omnispacewm/ospark.json"
before="$(ls -lT "$logs")"
output="$("$guard" "$programs/parktest" log)" || fail "parktest log: status $?"
[[ "$output" == "$logs/20261225T100001.000Z-gather-windows-4.log"*"the last one" ]] || fail "parktest log printed: $output"
[[ "$(ls -lT "$logs")" == "$before" ]] || fail "parktest log changed something"

echo "parktest log prints the last log and changes nothing"
