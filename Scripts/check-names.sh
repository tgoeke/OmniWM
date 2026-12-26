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

# The project, the parking display, our app and the domain, in any spelling. The brackets keep this line from finding itself.
old='omni[-_ .]?park|omniwm[ ](parking|dev([^e]|$))|summit[-_ ]?code[-_ ]?works'

# The files that Git has or would add. Each name ends with a zero byte, because Git changes unusual names otherwise.
files() { git ls-files -z -co --exclude-standard; }

# Reads such names. Prints each line, and each name, that has an old name.
search() {
    local file
    while IFS= read -r -d '' file; do
        [[ -e "$file" ]] || continue
        grep -aEinH -e "$old" -- "$file" || [[ $? -eq 1 ]] || fail "$file could not be read"
        ! grep -Eiq -e "$old" <<< "$file" || echo "The name of $file"
    done
}

# First, whether it would find one.
file="$folder/file"
for name in omni{,-,_,' ',.}park{,-check,Core} Omni{,-}Park OMNI{,_}PARK_SETTINGS "OmniWM"" Parking" "OmniWM"" Dev" com.summitcode{,-}works.x; do
    echo "a $name b" > "$file"
    [[ -n "$(printf '%s\0' "$file" | search)" ]] || fail "not found: $name"
done
# In a repository of its own, also with names that are not ASCII.
found="$(
    source Scripts/plain-git.sh
    mkdir "$folder/repository"
    cd "$folder/repository"
    git init -q
    echo "omni""park" > "Résumé 日本.md"
    echo "nothing" > "é-omni""park-file"
    files | search
)"
[[ "$found" == *"Résumé 日本.md:1:"* && "$found" == *"The name of é-"* ]] || fail "not found in a file with an unusual name: $found"
for name in OmniSpaceParkCore ospark OmniWM "OmniSpaceWM Parking" works.summitcode.omnispacewm "OmniWM parks" "OmniWM developers"; do
    echo "a $name b" > "$file"
    [[ -z "$(printf '%s\0' "$file" | search)" ]] || fail "refused: $name"
done

files > "$folder/files"
[[ $(tr -dc '\0' < "$folder/files" | wc -c) -gt 100 ]] || fail "Git did not list the files"
found="$(search < "$folder/files")"
[[ -z "$found" ]] || fail "old names, which docs/testing.md explains:"$'\n'"$found"

echo "No old name is left"
