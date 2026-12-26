#!/bin/bash
# Says whether the package was installed or removed as it should be. It only reads. The workflow on GitHub does the rest.
# Usage: check-installed-package.sh before|VERSION|removed FILE   `before` writes FILE, and the others compare with it.
set -euo pipefail
state="$1"
file="$2"
id=com.summitcodeworks.omnispacewm.gather-windows
program=/usr/local/bin/gather-windows
documents=/usr/local/share/doc/gather-windows
settings="$HOME/.config/omnipark"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

# What no package may change: the folders that were there, and the settings.
surroundings() {
    stat -f '%Su %Sg %Lp %N' /usr/local /usr/local/bin /usr/local/share "$settings"
    ls -lTRA "$settings"
    cat "$settings/settings.json"
}

# Every program with this name in /usr/local and in the folders where a terminal looks.
copies() {
    local folder folders
    IFS=: read -r -a folders <<< "$PATH:$HOME/.local/bin"
    {
        find /usr/local -name gather-windows ! -type d || exit 1
        for folder in "${folders[@]}"; do
            [[ ! -d "$folder" ]] || find "$(cd "$folder" && pwd -P)" -maxdepth 1 -name gather-windows ! -type d || exit 1
        done
    } | sort -u
}

all="$(pkgutil --pkgs)" || fail "the receipts cannot be read"
receipts="$(grep -i gather-windows <<< "$all" || true)"
found="$(copies)" || fail "not every folder could be searched for copies"

if [[ "$state" == before || "$state" == removed ]]; then
    [[ -z "$found" && -z "$receipts" && ! -e "$documents" ]] || fail "$state: there is a package: $found $receipts"
else
    [[ "$found" == "$program" ]] || fail "not one copy: $found"
    [[ "$(command -v gather-windows)" == "$program" ]] || fail "a terminal does not find $program"
    [[ "$receipts" == "$id" ]] || fail "other receipts: $receipts"
    [[ "$(pkgutil --pkg-info "$id")" == *$'\n'"version: $state"$'\n'* ]] || fail "the receipt has another version"
    [[ "$("$program" --version)" == "gather-windows $state (commit "* ]] || fail "$("$program" --version) is installed"
    [[ "$(stat -f '%Su %Sg %Lp' "$program")" == "root wheel 755" ]] || fail "$(stat -f '%Su %Sg %Lp %N' "$program")"
    [[ "$(ls -A "$documents" | tr '\n' ' ')" == "Instructions.txt LICENSE " ]] || fail "other documents"
fi
if [[ "$state" == before ]]; then
    surroundings > "$file"
else
    surroundings | diff "$file" - || fail "$state: folders or settings changed"
fi
echo "As it should be: $state"
