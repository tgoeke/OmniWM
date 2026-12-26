#!/bin/bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: Scripts/check-original.sh [branch or commit hash]

Says whether a branch (omni-dev by default) contains the newest release of the
original OmniWM. Changes nothing in this repository.

Exit status:
  0  the newest release is contained
  1  there are newer releases
  2  could not check

Settings (environment variables):
  OMNIWM_ORIGINAL_URL      address of the original, or of a complete copy of it
                           (default: https://github.com/OmniNull/OmniWM)
  OMNIWM_ORIGINAL_TIMEOUT  seconds to wait for the original (default: 20)
  OMNIWM_ORIGINAL_GRACE    seconds between asking a stuck connection to end
                           and killing it (default: 1)
USAGE
}

result=2
reason="a step failed."
work=""

finish() {
  local groups group
  set +e
  trap '' INT TERM HUP ALRM
  groups="$(jobs -p)"
  if [ -n "$groups" ]; then
    for group in $groups; do kill -TERM -- "-$group" 2>/dev/null; done
    sleep "$grace"
    for group in $groups; do kill -KILL -- "-$group" 2>/dev/null; done
    wait 2>/dev/null
  fi
  if [ -n "$work" ] && ! rm -rf "$work"; then
    result=2
    reason="the temporary folder $work could not be deleted."
  fi
  if [ "$result" -eq 2 ]; then
    printf 'Could not check: %s' "$reason" | tr -d '[:cntrl:]' |
      sed -E 's/[?#][^[:space:]]*//g; s#[^/[:space:]]*@##g' >&2
    echo >&2
  fi
  exit "$result"
}

cannot_check() {
  reason="$*"
  exit 2
}

trap finish EXIT
trap 'cannot_check "interrupted."' INT TERM HUP

name="${1-omni-dev}"
if [ "$#" -gt 1 ] || [[ "$name" == -* ]]; then
  usage >&2
  cannot_check "wrong arguments."
fi
address="${OMNIWM_ORIGINAL_URL:-https://github.com/OmniNull/OmniWM}"
limit="${OMNIWM_ORIGINAL_TIMEOUT:-20}"
grace="${OMNIWM_ORIGINAL_GRACE:-1}"
[[ "$limit" =~ ^[1-9][0-9]{0,4}$ ]] || cannot_check "OMNIWM_ORIGINAL_TIMEOUT must be 1 to 99999 seconds."
[[ "$grace" =~ ^[0-9]{1,2}$ ]] || cannot_check "OMNIWM_ORIGINAL_GRACE must be 0 to 99 seconds."

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
work="$(mktemp -d "${TMPDIR:-/tmp}/check-original.XXXXXX")"

environment=(
  "PATH=$PATH" "HOME=$work" "TMPDIR=$work" LC_ALL=C
  GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_NO_LAZY_FETCH=1
  GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/usr/bin/false SSH_ASKPASS=/usr/bin/false
  "GIT_SSH_COMMAND=ssh -F /dev/null -o BatchMode=yes"
)
for variable in http_proxy https_proxy HTTPS_PROXY all_proxy ALL_PROXY no_proxy NO_PROXY; do
  [ -z "${!variable:-}" ] || environment+=("$variable=${!variable}")
done

clean_git() {
  env -i "${environment[@]}" git -c credential.helper= -c gc.auto=0 -c maintenance.auto=false "$@"
}

in_copy() {
  clean_git --git-dir="$work/copy.git" "$@"
}

if commit="$(clean_git -C "$root" show-ref --verify --hash "refs/heads/$name" 2>/dev/null)"; then
  checked="branch $name (${commit:0:9})"
elif [[ "$name" =~ ^[0-9a-f]{7,40}$ ]] &&
  commit="$(clean_git -C "$root" rev-parse --verify --quiet "$name^{commit}")" && [[ "$commit" == "$name"* ]]; then
  checked="commit ${commit:0:9}"
else
  cannot_check "there is no branch or commit hash $name in $root."
fi
[ "$(clean_git -C "$root" rev-parse --is-shallow-repository)" = false ] ||
  cannot_check "this repository does not have its full history."

clean_git init --quiet --bare --template= "$work/copy.git"
in_copy fetch --quiet --no-tags "$root" "$commit:refs/heads/checked"
in_copy symbolic-ref HEAD refs/heads/checked

trap 'cannot_check "no complete answer from $address within $limit seconds (OMNIWM_ORIGINAL_TIMEOUT)."' ALRM
set -m
in_copy fetch --quiet --no-tags --update-shallow -- "$address" 'refs/tags/*:refs/tags/*' < /dev/null 2> "$work/errors" &
connection=$!
(sleep "$limit" && kill -ALRM "$$") &
timer=$!
set +m
status=0
wait "$connection" || status=$?
trap '' ALRM
kill -KILL -- "-$timer"
wait "$timer" 2>/dev/null || true
[ "$status" -eq 0 ] ||
  cannot_check "$address did not answer as expected. $(sed -nE '/^(fatal|error):/{p;q;}' "$work/errors")"
[ "$(in_copy rev-parse --is-shallow-repository)" = false ] || cannot_check "$address does not have its full history."

newest_first() {
  LC_ALL=C sort -r -t . -k 1,1nr -k 2,2nr -k 3,3nr -k 4,4nr
}

in_copy for-each-ref --format='%(refname:strip=2)' refs/tags > "$work/tags"
number='[0-9]+(\.[0-9]+){1,3}'
sed -nE "s/^v($number)\$/\\1/p" "$work/tags" | newest_first > "$work/releases"
sed -E "/^v$number\$/d; /^canary-/d; /beta/d" "$work/tags" > "$work/ignored"
highest="$(head -n 1 "$work/releases")"
[ -n "$highest" ] || cannot_check "$address has no release tags."
leading="$( (echo "$highest"; sed -nE 's/^[vV]?([0-9]+(\.[0-9]+)*).*/\1/p' "$work/ignored") | newest_first | sed -n 1p)"
[ "$leading" = "$highest" ] ||
  cannot_check "a tag for $leading looks newer than $highest, but is not a release tag that this script understands."

contained=""
newer=()
while read -r version; do
  status=0
  in_copy merge-base --is-ancestor "refs/tags/v$version" refs/heads/checked || status=$?
  case "$status" in
    0) contained="$version"; break ;;
    1) newer=("$version" ${newer[@]+"${newer[@]}"}) ;;
    *) cannot_check "the history of release $version could not be read." ;;
  esac
done < "$work/releases"

describe_newer() {
  local seen=(^refs/heads/checked) version date count status=0
  echo "Not current: $checked lacks ${#newer[@]} newer release(s) of the original."
  echo "Newest release it contains: ${contained:-none}"
  echo
  for version in "${newer[@]}"; do
    date="$(in_copy for-each-ref --format='%(creatordate:short)' "refs/tags/v$version")"
    count="$(in_copy rev-list --count "refs/tags/v$version" "${seen[@]}")"
    echo "  $version  $date  new commits: $count"
    seen+=("^refs/tags/v$version")
  done
  echo
  in_copy merge-tree --write-tree --name-only \
    refs/heads/checked "refs/tags/v$highest" > "$work/merge" 2> "$work/errors" || status=$?
  case "$status" in
    0) echo "Merging $highest, the newest release: no conflicts." ;;
    1)
      sed -e 1d -e '/^$/,$d' -e 's/^/  /' "$work/merge" > "$work/conflicts"
      if [ -s "$work/conflicts" ]; then
        echo "Merging $highest, the newest release: these files conflict:"
      else
        echo "Merging $highest, the newest release: a conflict that Git ties to no file:"
        sed -n 's/^CONFLICT/  &/p' "$work/merge" | tr -d '\000-\011\013-\037\177' > "$work/conflicts"
      fi
      cat "$work/conflicts"
      ;;
    *) cannot_check "the merge of $highest could not be tried. $(head -n 1 "$work/errors")" ;;
  esac
  in_copy diff-tree -r refs/heads/checked "refs/tags/v$highest" > "$work/changes"
  awk -F '\t' '$1 ~ /[: ]160000 / { print "Submodule differs, which this check cannot judge: " $2 }' "$work/changes"
}

if [ "$contained" = "$highest" ]; then
  answer=0
  echo "Current: $checked contains the newest release, $highest." > "$work/report"
elif [ "${#newer[@]}" -gt 0 ]; then
  answer=1
  describe_newer > "$work/report"
else
  cannot_check "the releases could not be compared."
fi
ignored="$(cat "$work/ignored")"
[ -z "$ignored" ] || echo "Ignored tags:" $ignored >> "$work/report"
cat "$work/report"
result="$answer"
