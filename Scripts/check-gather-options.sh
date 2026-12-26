#!/bin/bash
# Starts gather-windows with bad options and --version only, so it reads and moves no window.
# without-windows.sh makes sure of it, even if the arguments were accepted. `make build` builds it first.
# Usage: check-gather-options.sh [FOLDER-WITH-THE-PROGRAM]
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
program="${1:-$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)}/gather-windows"
home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
# macOS gives this folder to a program instead of the real home folder.
export CFFIXED_USER_HOME="$home"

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
refuses stray --version stray

for options in --version "--all --version"; do
    status=0
    read -r -a arguments <<< "$options"
    output="$(Scripts/without-windows.sh "$program" "${arguments[@]}" 2>&1)" || status=$?
    if [[ $status -ne 0 || ! "$output" =~ ^gather-windows\ [0-9]+\.[0-9]+\.[0-9]+\ \(commit\ [^\)]+\)$ ]]; then
        echo "FAILED: gather-windows $options: status $status, output: $output" >&2
        exit 1
    fi
done
# A run that could move a window would leave a log.
[[ -z "$(ls -A "$home")" ]] || { echo "FAILED: gather-windows --version created a file" >&2; exit 1; }

echo "Bad options are refused by gather-windows, and --version only prints the version"
