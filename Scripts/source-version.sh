#!/bin/bash
# Prints the version and the commit of this folder, such as "0.1.0 (commit 0123456ab)".
# Usage: source-version.sh [FILE.swift]   With a file, it is written there for gather-windows, if it has changed.
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(< VERSION)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "error: VERSION must be like 0.1.0, not: $version" >&2; exit 1; }
commit=unknown
# Not the commit of another repository that this folder happens to be in.
if [[ "$(git rev-parse --show-toplevel 2> /dev/null)" == "$(pwd -P)" ]] && head="$(git rev-parse --verify HEAD 2> /dev/null)"; then
    commit="${head:0:9}"
    # If Git cannot tell, the source does not count as clean either.
    changes="$(git --no-optional-locks status --porcelain --untracked-files=normal 2>&1)" || changes="unknown"
    [[ -z "$changes" ]] || commit+=", with uncommitted changes"
fi
text="$version (commit $commit)"

if [[ $# -eq 0 ]]; then
    echo "$text"
else
    code="let sourceVersion = \"$text\""
    # The same file again would make every build compile and link it again.
    [[ -e "$1" && "$(< "$1")" == "$code" ]] || echo "$code" > "$1"
fi
