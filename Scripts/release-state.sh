#!/bin/bash
# Stops if GitHub has a release for this tag, if the tag is on another commit now, or if that commit is
# not on the branch ospark, also because the branch was rewritten. It only reads.
# GitHub shows drafts only to a token that may write, so only the job that makes the draft sees all of them.
# Usage: release-state.sh TAG COMMIT [--tag-only]   --tag-only leaves out the releases. With GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
tag="$1"
commit="$2"
branch=ospark

fail() {
    echo "::error::$1"
    exit 1
}

there="$(gh api "repos/$GITHUB_REPOSITORY/commits/tags/$tag" --jq .sha)" || fail "GitHub did not say on which commit $tag is."
[[ "$there" == "$commit" ]] || fail "The tag $tag is on commit ${there:0:9} now, but this run is for ${commit:0:9}. No release was changed."
# How the commit relates to the branch. If they have nothing in common, GitHub gives an error.
place="$(gh api "repos/$GITHUB_REPOSITORY/compare/$branch...$commit" --jq .status)" ||
    fail "GitHub did not confirm that commit ${commit:0:9} is on the branch $branch. No release was changed."
[[ "$place" == identical || "$place" == behind ]] ||
    fail "Commit ${commit:0:9} is not on the branch $branch, so it is not released. Push it there first."
[[ "${3:-}" != --tag-only ]] || exit 0
found="$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases?per_page=100" \
    --jq ".[] | select(.tag_name == \"$tag\") | if .draft then \"draft \\\"\\(.name)\\\"\" else \"release \\\"\\(.name)\\\"\" end")" ||
    fail "GitHub did not list its releases, so an existing one could not be ruled out."
[[ -z "$found" ]] || fail "$tag already has a ${found//$'\n'/, a }. It was not changed. A published version is never replaced: make a new one. A draft that you do not want must be deleted by hand first."
