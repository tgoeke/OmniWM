#!/bin/bash
# Makes sure that no file and no file name has a name again that this project had before its first release.
# Usage: check-names.sh
set -euo pipefail
cd "$(dirname "$0")/.."
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

# The project, the parking display and the domain, in any spelling. The brackets keep this line from finding itself.
old='omni[-_ .]?park|omniwm[ ]parking|summit[-_ ]?code[-_ ]?works'

# Reads names of files. Prints each line, and each name, that has an old name.
search() {
    local file
    while IFS= read -r file; do
        [[ -e "$file" ]] || continue
        grep -aEinH -e "$old" -- "$file" || [[ $? -eq 1 ]] || fail "$file could not be read"
        ! grep -Eiq -e "$old" <<< "$file" || echo "The name of $file"
    done
}

# First, whether it would find one.
file="$folder/file"
for name in omni{,-,_,' ',.}park{,-check,Core} Omni{,-}Park OMNI{,_}PARK_SETTINGS "OmniWM"" Parking" com.summitcode{,-}works.x; do
    echo "a $name b" > "$file"
    [[ -n "$(search <<< "$file")" ]] || fail "not found: $name"
done
echo "nothing" > "$folder/an-omni""park-file"
[[ -n "$(search <<< "$folder/an-omni""park-file")" ]] || fail "not found in the name of a file"
for name in OmniSpaceParkCore ospark OmniWM "OmniSpaceWM Parking" works.summitcode.omnispacewm "OmniWM parks"; do
    echo "a $name b" > "$file"
    [[ -z "$(search <<< "$file")" ]] || fail "refused: $name"
done

# The files that Git has or would add.
git ls-files -co --exclude-standard > "$folder/files"
[[ $(wc -l < "$folder/files") -gt 100 ]] || fail "Git did not list the files"
found="$(search < "$folder/files")"
[[ -z "$found" ]] || fail "old names, which docs/testing.md explains:"$'\n'"$found"

echo "No old name is left"
