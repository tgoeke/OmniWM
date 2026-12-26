#!/bin/bash
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: Scripts/check-original.sh [branch]

Says whether a branch (omni-dev by default) contains the newest release of the
original OmniWM. Changes nothing in this repository.

Exit status:
  0  the branch contains the newest release
  1  there are newer releases
  2  could not check

Settings (environment variables):
  OMNIWM_ORIGINAL_URL      address of the original repository
                           (default: https://github.com/OmniNull/OmniWM)
  OMNIWM_ORIGINAL_TIMEOUT  seconds to wait for each of the two connections
                           (default: 20)
USAGE
}

result=2
work=""
job=""

stop_job() {
  [ -z "$job" ] && return
  kill -TERM -- "-$job" 2>/dev/null
  wait "$job" 2>/dev/null
  job=""
}

finish() {
  trap '' INT TERM HUP
  stop_job
  [ -z "$work" ] || rm -rf "$work"
  exit "$result"
}

trap finish EXIT
trap 'exit 2' INT TERM HUP

cannot_check() {
  echo "Could not check: $*" >&2
  exit 2
}

if [ "$#" -gt 1 ]; then
  usage >&2
  exit 2
fi
branch="${1-omni-dev}"
case "$branch" in
  ''|-*)
    usage >&2
    exit 2
    ;;
esac

address="${OMNIWM_ORIGINAL_URL:-https://github.com/OmniNull/OmniWM}"
limit="${OMNIWM_ORIGINAL_TIMEOUT:-20}"
[[ "$limit" =~ ^[1-9][0-9]{0,4}$ ]] ||
  cannot_check "OMNIWM_ORIGINAL_TIMEOUT must be a whole number of seconds from 1 to 99999."

command -v git >/dev/null 2>&1 || cannot_check "Git is not installed."
for name in $(git rev-parse --local-env-vars); do
  case "$name" in
    GIT_CONFIG_PARAMETERS|GIT_CONFIG_COUNT) ;;
    *) unset "$name" ;;
  esac
done
export LC_ALL=C
export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/usr/bin/false SSH_ASKPASS=/usr/bin/false
export GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh} -o BatchMode=yes"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" || cannot_check "the repository was not found."
commit="$(git -C "$root" rev-parse --verify --quiet "refs/heads/$branch^{commit}" ||
  git -C "$root" rev-parse --verify --quiet "$branch^{commit}")" ||
  cannot_check "there is no branch or commit named $branch in $root."
[ "$(git -C "$root" rev-parse --is-shallow-repository)" = false ] ||
  cannot_check "this repository does not have its full history."
objects="$(cd "$root" && cd "$(git rev-parse --git-path objects)" && pwd -P)" ||
  cannot_check "the objects of this repository were not found."

work="$(mktemp -d "${TMPDIR:-/tmp}/check-original.XXXXXX")" || cannot_check "no temporary folder."
copy="$work/copy.git"
{
  git init --quiet --bare --template= "$copy" &&
    mkdir -p "$copy/objects/info" &&
    printf '%s\n' "$objects" > "$copy/objects/info/alternates" &&
    git --git-dir="$copy" update-ref refs/heads/checked "$commit" &&
    git --git-dir="$copy" symbolic-ref HEAD refs/heads/checked &&
    mkfifo "$work/done" &&
    exec 3<>"$work/done"
} || cannot_check "the temporary copy could not be prepared."

in_copy() {
  git --git-dir="$copy" "$@"
}

ask_original() {
  local status detail
  set -m
  (
    in_copy -c credential.helper= "$@" > "$work/answer" 2> "$work/errors" < /dev/null
    echo "$?" >&3
  ) &
  job=$!
  set +m
  if ! read -r -t "$limit" -u 3 status; then
    stop_job
    cannot_check "no complete answer from $address within $limit seconds. OMNIWM_ORIGINAL_TIMEOUT sets the limit."
  fi
  wait "$job" 2>/dev/null
  job=""
  if [ "$status" -ne 0 ]; then
    detail="$(grep -E '^(fatal|error):' "$work/errors" | head -n 1)"
    cannot_check "$address did not answer as expected. ${detail:-Git ended with status $status.}"
  fi
}

ask_original ls-remote --tags -- "$address"

releases="$(awk '
  {
    peeled = sub(/\^\{\}$/, "", $2)
    if ($2 !~ /^refs\/tags\/v[0-9]+(\.[0-9]+)+$/) next
    version = substr($2, 12)
    if (peeled || !(version in commits)) commits[version] = $1
  }
  END { for (version in commits) print version, commits[version] }
' "$work/answer" | sort -t . -k 1,1nr -k 2,2nr -k 3,3nr -k 4,4nr)" ||
  cannot_check "the list of releases could not be read."
[ -n "$releases" ] || cannot_check "$address has no release tags."

newer=()
contained=""
while read -r version release; do
  if in_copy cat-file -e "$release^{commit}" 2>/dev/null; then
    in_copy merge-base --is-ancestor "$release" "$commit" 2>/dev/null
    case "$?" in
      0)
        contained="$version"
        break
        ;;
      1) ;;
      *) cannot_check "the history of release $version could not be read." ;;
    esac
  fi
  newer=("$version" ${newer[@]+"${newer[@]}"})
done <<< "$releases"

checked="$branch ($(in_copy rev-parse --short=9 "$commit"))"
if [ "${#newer[@]}" -eq 0 ]; then
  echo "Current: $checked contains the newest release, $contained."
  result=0
  exit
fi

refspecs=()
for version in "${newer[@]}"; do
  refspecs+=("refs/tags/v$version:refs/tags/v$version")
done
ask_original -c gc.auto=0 -c maintenance.auto=false -c fetch.writeCommitGraph=false \
  fetch --quiet --no-tags --no-write-fetch-head -- "$address" "${refspecs[@]}"

report="$work/report"
{
  echo "Not current: $checked lacks ${#newer[@]} newer release(s) of the original."
  echo "Newest release it contains: ${contained:-none}"
  echo
} > "$report" || cannot_check "the report could not be written."

seen=("^$commit")
for version in "${newer[@]}"; do
  tag="refs/tags/v$version"
  date="$(in_copy for-each-ref --format='%(creatordate:short)' "$tag")" && [ -n "$date" ] ||
    cannot_check "the date of release $version could not be read."
  count="$(in_copy rev-list --count "$tag" "${seen[@]}" 2>/dev/null)" ||
    cannot_check "the commits of release $version could not be counted."
  echo "  $version  $date  new commits: $count" >> "$report"
  seen+=("^$tag")
done

newest="${newer[${#newer[@]}-1]}"
echo >> "$report"
for version in "${newer[@]}"; do
  tag="refs/tags/v$version"
  if [ "$version" != "$newest" ]; then
    in_copy merge-base --is-ancestor "$tag^{commit}" "refs/tags/v$newest^{commit}" 2>/dev/null
    case "$?" in
      0) continue ;;
      1) ;;
      *) cannot_check "the history of release $version could not be read." ;;
    esac
  fi
  in_copy -c core.quotePath=false merge-tree --write-tree --name-only --no-messages \
    "$commit" "$tag^{commit}" > "$work/merge" 2> "$work/errors"
  case "$?" in
    0) echo "Merging $version: no conflicts." >> "$report" ;;
    1)
      {
        echo "Merging $version: these files conflict:"
        sed -e 1d -e 's/^/  /' "$work/merge"
      } >> "$report"
      ;;
    *) cannot_check "the merge of $version could not be tried. $(head -n 1 "$work/errors")" ;;
  esac
done

cat "$report" || cannot_check "the report could not be shown."
result=1
