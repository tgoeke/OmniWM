#!/bin/bash
# Tries the scripts of a release with a throwaway Git repository and stand-ins for GitHub and Apple.
# No key, no network, and nothing of this Mac changes. check-signing.sh tries the signing itself.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/plain-git.sh
folder="$(mktemp -d)"
trap 'rm -rf "${folder:?}"' EXIT
export GITHUB_REPOSITORY=owner/tools FAKE="$folder/github"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}
# Usage: stops TEXT COMMAND   The command must fail and say the text.
stops() {
    local text="$1" output
    shift
    if output="$("$@" 2>&1 < /dev/null)"; then fail "it went on, and should have said: $text"; fi
    [[ "$output" == *"$text"* ]] || fail "it said: $output, and not: $text"
}

# GitHub: a list of releases in a file. Like the real one, it hides drafts from a token that may not write.
mkdir "$folder/bin" "$FAKE"
cat > "$folder/bin/gh" <<'GH'
#!/bin/bash
set -euo pipefail
[[ "$1" == api ]]
shift
method=GET filter=. input="" url=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -X) method="$2"; shift ;;
        --jq) filter="$2"; shift ;;
        --input) input="$2"; shift ;;
        -H) shift ;;
        --paginate) ;;
        *) url="$1" ;;
    esac
    shift
done
echo "$method $url" >> "$FAKE/calls"
[[ "$(cat "$FAKE/broken" 2> /dev/null)" != "$method $url" ]] || { echo "HTTP 500" >&2; exit 1; }
base="repos/$GITHUB_REPOSITORY"
all="$FAKE/releases"
save() { cat > "$all.new"; mv "$all.new" "$all"; }
case "$method $url" in
    "GET $base/commits/tags/"*)
        # The tag moves once the draft is there.
        [[ ! -e "$FAKE/moves" || "$(jq length "$all")" == 0 ]] || echo 1111111111 > "$FAKE/${url##*/}"
        jq -n --arg sha "$(cat "$FAKE/${url##*/}")" '{$sha}' ;;
    "GET $base/compare/ospark..."*)
        # The branch is rewritten once the draft is there.
        if [[ ! -e "$FAKE/rewritten" || "$(jq length "$all")" == 0 ]] &&
            git -C "$FAKE/../origin" merge-base --is-ancestor "${url##*...}" refs/heads/ospark 2> /dev/null; then
            echo '{"status": "behind"}'
        else
            echo '{"status": "diverged"}'
        fi ;;
    "GET $base/releases?per_page=100")
        jq --arg token "$GH_TOKEN" 'map(select($token == "write" or (.draft | not)))' "$all" ;;
    "POST $base/releases")
        [[ "$GH_TOKEN" == write ]]
        jq --slurpfile new <(cat) '. + [$new[0] + {id: (length + 1)}]' "$all" | save
        jq '.[-1] + {upload_url: "https://uploads.example/assets{?name,label}"}' "$all"
        [[ ! -e "$FAKE/other" ]] || jq '. + [.[-1] + {id: 99}]' "$all" | save ;;
    "POST https://uploads.example/assets?name="*) cp "$input" "$FAKE/asset"; echo "${url#*=}" > "$FAKE/asset-name"; echo '{"id": 7}' ;;
    "GET $base/releases/assets/7") cat "$FAKE/asset"; cat "$FAKE/damage" 2> /dev/null || true ;;
    "PATCH $base/releases/"*)
        jq --slurpfile new <(cat) --argjson id "${url##*/}" 'map(if .id == $id then . + $new[0] else . end)' "$all" | save
        jq --argjson id "${url##*/}" '.[] | select(.id == $id) + {html_url: "https://example/draft"}' "$all" ;;
    *) echo "unexpected: $method $url" >&2; exit 1 ;;
esac > "$FAKE/answer"
if [[ "$url" == */assets/7 ]]; then cat "$FAKE/answer"; else jq -r "$filter" "$FAKE/answer"; fi
GH
chmod +x "$folder/bin/gh"
export PATH="$folder/bin:$PATH" GH_TOKEN=read
echo '[]' > "$FAKE/releases"

echo "- A tag is released only if it fits VERSION, the branch and the releases"
git init -q --bare "$folder/origin"
copy="$folder/copy"
git init -q "$copy"
mkdir "$copy/Scripts"
cp Scripts/check-release.sh Scripts/release-state.sh "$copy/Scripts/"
in_copy() {
    git -C "$copy" -c user.name=check -c user.email=check@example.invalid -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null "$@"
}
echo 1.2.3 > "$copy/VERSION"
in_copy add -A
in_copy commit -q -m first
in_copy remote add origin "$folder/origin"
in_copy push -q origin HEAD:refs/heads/ospark
good="$(git -C "$copy" rev-parse HEAD)"
echo "$good" > "$FAKE/tools-v1.2.3"
check=("$copy/Scripts/check-release.sh")
"${check[@]}" tools-v1.2.3 > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "a good tag was refused"; }
stops "VERSION says 1.2.3" "${check[@]}" tools-v1.2.4
for tag in tools-v1.2 v1.2.3 tools-v1.2.3-rc1 'tools-v1.2.3" or true' ""; do
    stops "must be like tools-v0.1.0" "${check[@]}" "$tag"
done
in_copy commit -q --allow-empty -m "Not pushed"
git -C "$copy" rev-parse HEAD > "$FAKE/tools-v1.2.3"
stops "is not on the branch ospark" "${check[@]}" tools-v1.2.3
# The branch may have gone on since, but the tag may not have moved.
in_copy push -q origin HEAD:refs/heads/ospark
in_copy checkout -q --detach "$good"
stops "but this run is for ${good:0:9}" "${check[@]}" tools-v1.2.3
echo "$good" > "$FAKE/tools-v1.2.3"
"${check[@]}" tools-v1.2.3 > /dev/null || fail "an older commit of the branch was refused"
echo '[{"id": 1, "tag_name": "tools-v1.2.3", "name": "old", "draft": false}]' > "$FAKE/releases"
stops 'already has a release "old"' "${check[@]}" tools-v1.2.3
echo '[{"id": 1, "tag_name": "tools-v1.2.30", "name": "old", "draft": false}]' > "$FAKE/releases"
"${check[@]}" tools-v1.2.3 > /dev/null || fail "the release of another version counts"
echo "GET repos/owner/tools/releases?per_page=100" > "$FAKE/broken"
stops "could not be ruled out" "${check[@]}" tools-v1.2.3
echo "GET repos/owner/tools/compare/ospark...$good" > "$FAKE/broken"
stops "did not confirm" "${check[@]}" tools-v1.2.3
rm "$FAKE/broken"

echo "- A draft has everything, and one that exists is never touched"
package="$folder/gather-windows-1.2.3.pkg"
echo "a package" > "$package"
sum="$(shasum -a 256 "$package" | cut -d ' ' -f 1)"
draft=(Scripts/draft-release.sh tools-v1.2.3 "$good" "$package" "$sum")
export GH_TOKEN=write
repair() {
    rm -f "${FAKE:?}/damage" "${FAKE:?}/broken" "${FAKE:?}/other" "${FAKE:?}/calls" "${FAKE:?}/moves" "${FAKE:?}/rewritten"
    echo "$good" > "$FAKE/tools-v1.2.3"
}
reset() {
    repair
    echo "${1:-[]}" > "$FAKE/releases"
}
reset
"${draft[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "no draft was made"; }
one() { jq -r ".[0].$1" "$FAKE/releases"; }
[[ "$(jq length "$FAKE/releases")" == 1 && "$(one draft)" == true && "$(one make_latest)" == false &&
    "$(one tag_name)" == tools-v1.2.3 && "$(one target_commitish)" == "$good" && "$(one name)" == "gather-windows 1.2.3" ]] || fail "another draft: $(cat "$FAKE/releases")"
body="$(one body)"
[[ "$body" == *"$sum"* && "$body" == *"$good"* && "$body" != *"{{"* ]] || fail "the notes lack something: $body"
cmp "$package" "$FAKE/asset"
[[ "$(< "$FAKE/asset-name")" == gather-windows-1.2.3.pkg ]] || fail "the file has another name"

for kind in true false; do
    reset "[{\"id\": 1, \"tag_name\": \"tools-v1.2.3\", \"name\": \"old\", \"draft\": $kind}]"
    cp "$FAKE/releases" "$folder/before"
    stops "already has a" "${draft[@]}"
    cmp "$FAKE/releases" "$folder/before"
    ! grep -v ^GET "$FAKE/calls" || fail "it changed something"
done
reset
stops "is not the one that was signed" Scripts/draft-release.sh tools-v1.2.3 "$good" "$package" "x$sum"
echo "$good" > "$FAKE/tools-v1.2.4"
stops "and not gather-windows-1.2.4.pkg" Scripts/draft-release.sh tools-v1.2.4 "$good" "$package" "$sum"
stops "but this run is for 000000000" Scripts/draft-release.sh tools-v1.2.3 000000000000 "$package" "$sum"
[[ "$(< "$FAKE/releases")" == "[]" ]] || fail "it made a draft of the wrong thing"

# Whatever fails later, the draft is named so that nobody publishes it, and the next run stops at it.
unfinished() {
    stops "$1" "${draft[@]}"
    [[ "$(one name)" == UNFINISHED* && "$(one draft)" == true ]] || fail "$1: the draft does not look unfinished"
    repair
    stops "already has a" "${draft[@]}"
}
echo "POST https://uploads.example/assets?name=gather-windows-1.2.3.pkg" > "$FAKE/broken"
unfinished "was not uploaded"
reset
echo more > "$FAKE/damage"
unfinished "GitHub has another file"
reset
touch "$FAKE/other"
unfinished "something else made one meanwhile"
reset
touch "$FAKE/moves"
unfinished "The tag or the branch changed"
reset
touch "$FAKE/rewritten"
unfinished "is not on the branch ospark"
reset
echo "PATCH repos/owner/tools/releases/1" > "$FAKE/broken"
unfinished "The notes were not added"

# With words of the key of the test, which must not count as that key.
canary="a secret line of the developer $$"
export UNRELATED_TOKEN="$canary"
echo "- Apple's answers, a wait that is too short and a cancelled run leave no key"
cat > "$folder/bin/notary" <<'NOTARY'
#!/bin/bash
echo "$*" >> "$FAKE/notary-calls"
# Only whether the key is there, by its name: the rest of the environment is that of the developer.
[[ -z "${NOTARY_KEY_P8+set}" ]] || echo "$1" >> "$FAKE/key-in-environment"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --key) cat "$2" > "$FAKE/key" ;;
        submit | wait | info | log) command="$1" ;;
    esac
    shift
done
id=01234567-89ab-cdef-0123-456789abcdef
case "$command" in
    submit) [[ ! -e "$FAKE/slow" ]] || exec sleep 60; echo "{\"id\": \"$id\"}" ;;
    wait) [[ ! -e "$FAKE/hang" ]] || { touch "$FAKE/waiting"; exec sleep 60; }; exit 1 ;;
    info) echo "{\"id\": \"$id\", \"status\": \"$(cat "$FAKE/status")\"}" ;;
    log) echo '{"issues": [{"severity": "error", "path": "a.pkg", "message": "reason of Apple"}]}' ;;
esac
NOTARY
cat > "$folder/bin/staple" <<'STAPLE'
#!/bin/bash
[[ ! -e "$SIGNING_FOLDER/notary.p8" ]] || { echo "the key is still there"; exit 1; }
echo try >> "$FAKE/staple-calls"
[[ "$(($(wc -l < "$FAKE/staple-calls")))" -ge "$(cat "$FAKE/staple-needs")" ]]
STAPLE
chmod +x "$folder/bin/"*
export NOTARYTOOL="$folder/bin/notary" STAPLER="$folder/bin/staple" STAPLE_TRIES=3 STAPLE_PAUSE=1s
export SIGNING_FOLDER="$folder/signing-keys"
export NOTARY_KEY_P8="secret line 1
secret line 2" NOTARY_KEY_ID=ID NOTARY_ISSUER_ID=ISSUER
notarize=(Scripts/sign-package.sh notarize "$package")
no_key() { [[ ! -e "$SIGNING_FOLDER" ]] || fail "$1: the folder with the key is left"; }

echo 3 > "$FAKE/staple-needs"
echo Accepted > "$FAKE/status"
"${notarize[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "an accepted package failed"; }
no_key accepted
grep -q "Apple accepted it, but says: error: a.pkg: reason of Apple" "$folder/output" || fail "the remarks of Apple are missing"
[[ "$(< "$FAKE/key")" == "$NOTARY_KEY_P8" && "$(wc -l < "$FAKE/key")" -eq 2 ]] || fail "the key was not written as it is"
! grep -q "secret line" "$FAKE/notary-calls" "$folder/output" && [[ ! -e "$FAKE/key-in-environment" ]] ||
    fail "the key was in a command, its environment or the log"
grep -q -- "--timeout 1800s" "$FAKE/notary-calls" || fail "it does not wait 30 minutes by default"
rm "$FAKE/staple-calls"
echo 4 > "$FAKE/staple-needs"
stops "could not be attached" "${notarize[@]}"
no_key "not attached"
echo Invalid > "$FAKE/status"
stops "reason of Apple" "${notarize[@]}"
stops "did not accept the package: Invalid" "${notarize[@]}"
no_key refused
echo "In Progress" > "$FAKE/status"
stops "no result after 5m" env NOTARY_WAIT=5m "${notarize[@]}"
no_key "too short"
for name in NOTARY_SUBMIT NOTARY_WAIT NOTARY_ANSWER STAPLE_PAUSE SIGNING_LIMIT; do
    stops "$name must be like 30m" env "$name=long" "${notarize[@]}"
    stops "$name must be like 30m" env "$name=0s" "${notarize[@]}"
done
# Neither a slow upload nor a program that hangs after its wait can use up the time for deleting the key.
touch "$FAKE/slow"
stops "could not be sent to Apple in time" env NOTARY_SUBMIT=1s "${notarize[@]}"
no_key "a slow upload"
rm "$FAKE/slow"
touch "$FAKE/hang"
started=$SECONDS
stops "no result after 1s" env NOTARY_WAIT=1s NOTARY_ANSWER=1s "${notarize[@]}"
((SECONDS - started < 30)) || fail "a program that hangs is not stopped after its limit"
no_key "a wait that hangs"
stops "is missing" env NOTARY_KEY_P8= "${notarize[@]}"
touch "$FAKE/hang"
# As GitHub cancels a step. A script started with & would ignore the first signal, so perl turns it on again.
for signal in INT TERM; do
    rm -f "${FAKE:?}/waiting"
    perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' "${notarize[@]}" > "$folder/output" 2>&1 &
    script=$!
    for ((i = 0; i < 100; i++)); do [[ ! -e "$FAKE/waiting" ]] || break; sleep 0.1; done
    [[ -e "$FAKE/waiting" && -e "$SIGNING_FOLDER/notary.p8" ]] || fail "it does not wait for Apple"
    started=$SECONDS
    kill -$signal "$script"
    if wait "$script"; then fail "a cancelled run counts as passed"; fi
    ((SECONDS - started <= 5)) || fail "a cancelled run went on, and GitHub would have killed it"
    no_key "cancelled with $signal"
done
mkdir "$SIGNING_FOLDER"
touch "$SIGNING_FOLDER/notary.p8"
stops "exists already" "${notarize[@]}"
Scripts/sign-package.sh clean > /dev/null
no_key "after a killed run"
mkdir "$folder/mine"
stops "must be named signing-keys" env SIGNING_FOLDER="$folder/mine" Scripts/sign-package.sh clean
[[ -e "$folder/mine" ]] || fail "it deleted another folder"

! grep -rqF "$canary" "$folder" || fail "the environment of the developer was written to a file"
unset UNRELATED_TOKEN

echo "- The list of keychains changes only on GitHub's machine, and only if it could be read"
# Whatever the environment claims, no script may do these. Only check.yml does.
! grep -rnE --exclude=check-release-scripts.sh --exclude=check-workflows.rb --exclude=check-gather-options.sh \
    '^[^#]*(sudo|add-trusted-cert|security (add-certificates|trust-settings-import))' Scripts Makefile ||
    fail "a script changes what macOS trusts, or uses sudo"
source Scripts/keychain-list.sh
# Both stop before they do anything, also if this check is broken: the package and the keys are missing.
for machine in "" self-hosted; do
    stops "full is only for" Scripts/check-signing.sh full "$machine" "$folder/none"
    stops "GitHub's own machine" Scripts/sign-package.sh program "$folder/none" "$folder/none.pkg" "$machine"
done
for variables in "GITHUB_ACTIONS= RUNNER_ENVIRONMENT=github-hosted" "GITHUB_ACTIONS=true RUNNER_ENVIRONMENT=self-hosted"; do
    stops "full is only for" env $variables Scripts/check-signing.sh full github-hosted "$folder/none"
    stops "GitHub's own machine" env $variables Scripts/sign-package.sh program "$folder/none" "$folder/none.pkg" github-hosted
done
mkdir "$folder/others"
touch "$folder/others/"{root,root-key,intermediate,leaf,Application,Installer,mine}
stops "Run make check first" env GITHUB_ACTIONS=true RUNNER_ENVIRONMENT=github-hosted \
    Scripts/check-signing.sh full github-hosted "$folder/others" "$folder/none"
[[ -e "$folder/others/mine" ]] || fail "it deleted a folder that it did not make"
stops "GitHub's own machine" env -u NOTARYTOOL -u STAPLER GITHUB_JOB=sign Scripts/sign-package.sh sign "$folder/none" "$folder/none.pkg"
# Usage: reads STATUS TEXT   With a stand-in for `security`.
reads() {
    (limited() { "$@"; }
    security() { printf '%s' "$text"; return "$status"; }
    status="$1" text="$2"
    read_keychains "$folder/list" || { echo "$problem"; exit 1; }
    printf '%s\n' ${keychains[@]+"${keychains[@]}"})
}
[[ "$(reads 0 $'    "/a/login.keychain-db"\n    "/b/with space.keychain-db"\n')" == $'/a/login.keychain-db\n/b/with space.keychain-db' ]] ||
    fail "it read another list"
stops "could not be read" reads 1 $'    "/a/login.keychain-db"\n'
stops "could not be read" reads 0 $'    "/a/login.keychain-db"\nerror\n'
stops "is empty" reads 0 ""

echo "- In the workflows, only the signing can reach the keys, only the draft can write, and no check is left out"
workflows() { /usr/bin/ruby -ryaml Scripts/check-workflows.rb "$1"; }
workflows .github/workflows
# Usage: broken FILE CHANGE TEXT   Each of these mistakes must be seen. CHANGE is for sed.
broken() {
    rm -rf "${folder:?}/workflows"
    cp -R .github/workflows "$folder/workflows"
    sed -i '' -E "$2" "$folder/workflows/$1.yml"
    ! cmp -s "$folder/workflows/$1.yml" ".github/workflows/$1.yml" || fail "nothing was broken: $3"
    stops "$3" workflows "$folder/workflows"
}
broken tools-release 's/NOTARY_WAIT: 30m/NOTARY_WAIT: 40m/' "the step for Apple ends before the waits do"
broken tools-release 's/SIGNING_LIMIT: 45s/SIGNING_LIMIT: 50s/' "the signing step ends before its commands do"
broken tools-release 's/timeout-minutes: 101/timeout-minutes: 100/' "the job ends before its steps do"
broken tools-release 's/environment: release-signing/environment: release/' "does not wait for the approval"
broken tools-release 's/^  contents: read/  contents: write/' "the token can do more"
broken tools-release 's/TAG: .*/TAG: ${{ secrets.NOTARY_KEY_ID }}/' "names a secret"
broken tools-release 's/exec (.*) notarize/echo ${{ secrets.NOTARY_KEY_ID }}; \1 notarize/' "a secret is in a command"
broken tools-release 's/if: always\(\)/if: success()/' "not always deleted"
broken tools-release 's/if: always\(\) .*/if: always()/' "not always deleted"
broken tools-release 's/id: machine/id: other/' "not always deleted"
broken tools-release 's/(download-artifact@)[0-9a-f]+/\1v8/' "not fixed to a commit"
broken tools-release 's/cancel-in-progress: false/cancel-in-progress: true/' "could overlap"
broken tools-release 's/tools-v\*/*/' "something else than a tag"
broken tools-release '/shasum -a 256 -c/d' "the tested checksum is not checked before the signing"
broken tools-release '/check-release.sh/s/run: .*/run: true/' "the tag is not checked again"
broken tools-release '/compare-packages.sh/d' "is not compared with the tested one"
broken tools-release '/check-signed-package.sh/d' "macOS is not asked"
broken tools-release 's/ref: .*/ref: ospark/' "something else than the tested commit"
broken tools-release 's|path: signed/.*|path: .|' "another file is uploaded"
broken tools-release 's/retention-days: 1/retention-days: 90/' "kept longer"
broken tools-release 's/SIGNING_PAUSE: 10s/SIGNING_PAUSE: 1m/' "the signing step ends before its commands do"
broken tools-release 's/TRUSTD_PAUSE: 2s/TRUSTD_PAUSE: 1m/' "the signing step ends before its commands do"
broken tools-release 's/STAPLE_TRIES: 5/&\n      PRODUCTSIGN: other/' "only for tests"
broken tools-release '/timeout-minutes: 3$/d' "has no time limit"
broken tools-release 's/steps.signed.outputs/steps.other.outputs/' "is not that of the signed package"
swapped="$(sed -n 's/^ *\(.*check-signed-package.sh.*\)/\1/p' .github/workflows/tools-release.yml)"
broken tools-release "/check-signed-package.sh/d; s|^( +)(./Scripts/compare-packages.sh .*)|\\1$swapped; \\2|" "in another order"
broken tools-release 's/^    needs: \[check, sign\]/&\n    if: always()/' "go on after a failure"
broken check 's/(upload-artifact@)[0-9a-f]+/\1v7/' "not fixed to a commit"
broken check 's/GH_TOKEN: .*/GH_TOKEN: ${{ secrets.NOTARY_KEY_ID }}/' "names a secret"
broken check 's/commit: .*steps.source.*/commit: ${{ steps.package.outputs.commit }}/' "the outputs come from other steps"
broken check '/name: Install, update/s/$/\n        if: false/' "a check can be left out"
broken check '/name: Try the signing/s/$/\n        if: github.ref_type == '"'branch'"'/' "a check can be left out"
broken check 's/if: always\(\)/if: success()/' "a check can be left out"
broken check '/check-signing.sh/d' "a check is missing"
broken check 's/(check-signing.sh full .*)/\1 || true/' "a failed command does not count"
broken check 's/check-signing.sh full "\$MACHINE"/check-signing.sh/' "the signing is not tried in full"
broken tools-release 's/ "\$MACHINE"$//' "the signing does not know the machine"
for file in check tools-release; do
    broken $file '/name: Is this a machine/,/run:/s/== github-hosted/!= other/' "does not start with the question about the machine"
done
broken check 's/jobs.check.outputs.checksum/jobs.check.outputs.version/' "the outputs of check.yml"
broken check 's|^( +)(./Scripts/check-package-contents.sh .*)|\1sudo installer -pkg "$package" -target /; \2|' "the commands of the installation are in another order"
broken check '/== github-hosted.*Trust is/d' "the signing is not tried in full"
broken check 's/retention-days: 7/retention-days: 1/' "kept longer"
broken check 's/id: source/id: other/' "not read right after the checkout"
broken check 's/^( +)make package$/\1true/' "not kept right after its installation passed"
broken check '/shasum -a 256 -c/d' "is not compared with the kept one"
rm -rf "${folder:?}/workflows"
cp -R .github/workflows "$folder/workflows"
# The two whole steps change places, and nothing else.
/usr/bin/ruby -ryaml - "$folder/workflows/check.yml" <<'SWAP'
file = YAML.load_file(ARGV[0])
steps = file["jobs"]["check"]["steps"]
install, keep = ["Install, update", "Keep it"].map { |name| steps.index { |step| step["name"].to_s.start_with?(name) } }
abort("the steps are not there") unless install && keep == install + 1
steps[install], steps[keep] = steps[keep], steps[install]
File.write(ARGV[0], YAML.dump(file))
SWAP
stops "not kept right after its installation passed" workflows "$folder/workflows"
for name in canary ci draft-pr greetings release website; do
    rm -rf "${folder:?}/workflows"
    cp -R .github/workflows "$folder/workflows"
    echo "name: Other" > "$folder/workflows/$name.yml"
    stops "$name.yml: the original project uses this file name" workflows "$folder/workflows"
done
for line in "environment: release-signing" 'env: { KEY: "${{ secrets.NOTARY_KEY_P8 }}" }' "permissions: write-all"; do
    rm -rf "${folder:?}/workflows"
    cp -R .github/workflows "$folder/workflows"
    echo "$line" > "$folder/workflows/other.yml"
    stops "another workflow, other.yml" workflows "$folder/workflows"
done

# Usage: run_of FILE JOB KEY VALUE   The commands of a step.
run_of() { /usr/bin/ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["jobs"][ARGV[1]]["steps"].find { |step| step[ARGV[2]] == ARGV[3] }["run"]' ".github/workflows/$1.yml" "${@:2}"; }
for file in "check check" "tools-release sign"; do
    run_of $file name "Is this a machine that GitHub throws away?" > "$folder/machine.sh"
    MACHINE=github-hosted bash -e "$folder/machine.sh" || fail "it refuses GitHub's machine"
    for machine in "" self-hosted; do stops "is not one of GitHub's: $machine" env MACHINE="$machine" bash -e "$folder/machine.sh"; done
done

echo "- The last look for keys fails if a keychain is still listed, or if the list cannot be read"
mkdir "$folder/last"
printf '#!/bin/bash\necho "${LISTED:-}"\nexit "${BROKEN:-0}"\n' > "$folder/last/security"
chmod +x "$folder/last/security"
run_of tools-release sign name "Leave no key behind" > "$folder/last.sh"
last() { (export PATH="$folder/last:$PATH"; bash -eo pipefail "$folder/last.sh"); }
last > /dev/null || fail "it fails without a keychain"
LISTED=/x/signing-keys/signing.keychain-db stops "still listed" last
BROKEN=1 stops "could not be read" last

echo "- The commit of the push is the one that is tested, also behind an annotated tag"
run_of check check id source > "$folder/source.sh"
in_copy tag --no-sign -a annotated -m "a tag"
source_step() { (cd "$copy" && GITHUB_SHA="$1" GITHUB_OUTPUT="$folder/step" bash -e "$folder/source.sh"); }
for pushed in "$good" "$(git -C "$copy" rev-parse annotated)"; do
    : > "$folder/step"
    source_step "$pushed" > /dev/null
    [[ "$(< "$folder/step")" == "commit=$good" ]] || fail "the step names: $(< "$folder/step")"
done
[[ "$(git -C "$copy" cat-file -t "$pushed")" == tag ]] || fail "the tag is not annotated"
stops "was checked out" source_step "$(git -C "$copy" rev-parse refs/remotes/origin/ospark)"

echo "The scripts of a release work, and nothing was signed or sent"
