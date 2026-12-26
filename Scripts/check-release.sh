#!/bin/bash
# Stops with a plain message if this folder must not be released under a tag. It runs before the slow checks.
# Usage: check-release.sh TAG   With GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
cd "$(dirname "$0")/.."
tag="$1"

fail() {
    echo "::error::$1"
    exit 1
}

[[ "$tag" =~ ^tools-v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "A release tag must be like tools-v0.1.0, not $tag."
version="$(< VERSION)"
[[ "$tag" == "tools-v$version" ]] || fail "The tag is $tag, but VERSION says $version. Correct VERSION, or use the tag tools-v$version."
commit="$(git rev-parse HEAD)"
Scripts/release-state.sh "$tag" "$commit"
echo "$tag can be released from commit ${commit:0:9}"
