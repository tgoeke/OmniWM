#!/bin/bash
# Signs the package of gather-windows, and has Apple notarize it. The release workflow runs it on GitHub.
# Usage: sign-package.sh sign PACKAGE SIGNED [github-hosted]     signs the program in it, and the package
#        sign-package.sh program PACKAGE SIGNED [github-hosted]  signs only the program, for a test
#        sign-package.sh notarize SIGNED         sends it to Apple, waits, and attaches the answer to the file
#        sign-package.sh clean                   deletes what a run that was killed may have left
#
# github-hosted    Says that GitHub throws this machine away, so the temporary keychain goes on its list of keychains.
#                  A release cannot leave it out, because the signing programs look there for Apple's certificate in between.
#                  Works only with GITHUB_ACTIONS=true and RUNNER_ENVIRONMENT=github-hosted, which GitHub sets.
# SIGNING_FOLDER   A folder named signing-keys that does not exist yet. The keys are only there, and it is deleted at every end.
# SIGNING_LIMIT    For each command that could wait for a person, such as a hidden dialog. Default: 45s
# SIGNING_PAUSE    Before the second try, if a signature failed. Default: 10s
# TRUSTD_PAUSE     After the restart of trustd, only with github-hosted. Default: 2s
# For signing:     DEVELOPER_ID_P12_BASE64, DEVELOPER_ID_P12_PASSWORD
# For Apple:       NOTARY_KEY_P8, NOTARY_KEY_ID, NOTARY_ISSUER_ID
# NOTARY_SUBMIT, NOTARY_WAIT, NOTARY_ANSWER   How long Apple has to take the package, for its result, and for every
#                  other answer. Default: 10m, 30m, 1m
# STAPLE_TRIES, STAPLE_PAUSE   How often to ask for the answer to attach, and the time between. Default: 5, 15s
# Only for tests, and refused in the job that signs a release:
#                  SIGN_WITHOUT_TIMESTAMP=yes, CODESIGN, PRODUCTSIGN, NOTARYTOOL, STAPLER
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
scripts="$(cd "$(dirname "$0")" && pwd)"
source "$scripts/keychain-list.sh"
folder="${SIGNING_FOLDER:?}"
[[ "$folder" == /* ]] || folder="$PWD/$folder"
# This folder gets deleted, so it can be no other one by mistake.
[[ "$folder" == */signing-keys ]] || { echo "::error::SIGNING_FOLDER must be named signing-keys."; exit 1; }
keychain="$folder/signing.keychain-db"
child=""

fail() {
    echo "::error::$1"
    exit 1
}

if [[ "${GITHUB_JOB:-}" == sign ]]; then
    for name in SIGN_WITHOUT_TIMESTAMP CODESIGN PRODUCTSIGN NOTARYTOOL STAPLER; do
        [[ -z "${!name+set}" ]] || fail "$name is only for tests, not for a release."
    done
fi

# Usage: seconds NAME DEFAULT   Turns a setting like 30m into seconds.
seconds() {
    local text="${!1:-$2}"
    [[ "$text" =~ ^([1-9][0-9]*)([smh])$ ]] || { echo "::error::$1 must be like 30m or 45s, not $text." >&2; return 1; }
    case "${BASH_REMATCH[2]}" in
        s) echo "${BASH_REMATCH[1]}" ;;
        m) echo $((BASH_REMATCH[1] * 60)) ;;
        h) echo $((BASH_REMATCH[1] * 3600)) ;;
    esac
}
limit="$(seconds SIGNING_LIMIT 45s)"

# Every path here is inside the one folder. The keychain goes first, because macOS also has it in a list.
clean() {
    [[ -z "$child" ]] || kill "$child" 2> /dev/null || true
    if [[ -e "$keychain" ]]; then
        perl -e 'alarm shift; exec @ARGV' "$limit" security delete-keychain "$keychain" > /dev/null 2>&1 < /dev/null || true
    fi
    rm -rf "${folder:?}"
    [[ ! -e "$folder" ]] || { echo "::error::The folder with the keys could not be deleted."; return 1; }
    echo "The keys and the temporary keychain are deleted."
}

# In the background, so that a cancelled run can stop it and still delete the keys.
background() {
    "$@" <&0 &
    child=$!
    local status=0
    wait "$child" || status=$?
    child=""
    return "$status"
}
within() { background perl -e 'alarm shift; exec @ARGV' "$@"; }
limited() { within "$limit" "$@"; }
# The command goes through a pipe, because every program can read the arguments of another one.
keychain_command() { limited security -i < <(printf '%s\n' "$1") > "$folder/output" 2>&1; }
quoted() {
    local text="${1//\\/\\\\}"
    printf '"%s"' "${text//\"/\\\"}"
}
# Apple's tools print the name on the certificate.
without_names() { sed -E 's/(Developer ID (Application|Installer)): [^"”]*/\1: …/g' "$folder/output"; }

# Usage: signature FILE COMMAND   Runs COMMAND, which makes or changes $attempt. If it fails, it runs once more, because
# it needs Apple's server for the time. The second try starts anew. FILE is copied to $attempt first, if it is not empty.
signature() {
    local file="$1" try
    shift
    for try in first second; do
        rm -rf "${folder:?}/attempt"
        mkdir "$folder/attempt"
        [[ -z "$file" ]] || cp -p "$file" "$attempt"
        ! limited "$@" < /dev/null > "$folder/output" 2>&1 || return 0
        without_names
        ! grep -qi "unable to build chain" "$folder/output" || echo "macOS did not find every certificate up to the root."
        echo "The $try try to sign failed."
        [[ $try == second ]] || background sleep "$signing_pause"
    done
    return 1
}

start() {
    [[ ! -e "$folder" ]] || fail "The folder for the keys exists already."
    mkdir -m 700 "$folder"
    trap clean EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
}

# Makes the keychain, and sets the hash of the one certificate and the name of the other.
open_keychain() {
    local file="$folder/certificates.p12" password identities kind
    local certificates="${DEVELOPER_ID_P12_BASE64:-}" p12_password="${DEVELOPER_ID_P12_PASSWORD:-}"
    unset DEVELOPER_ID_P12_BASE64 DEVELOPER_ID_P12_PASSWORD
    # Before the certificates are unpacked.
    [[ "$machine" != github-hosted ]] || read_keychains "$folder/output" || fail "$problem"
    # Without a password, macOS would open a dialog.
    [[ -n "$certificates" && -n "$p12_password" ]] || fail "The certificates or their password are missing."
    [[ "$p12_password" != *$'\n'* ]] || fail "The password of the certificates has more than one line."
    printf '%s' "$certificates" | base64 -D > "$file" || fail "The certificates are not in Base64."

    password="$(openssl rand -hex 32)"
    keychain_command "create-keychain -p $password $(quoted "$keychain")" || fail "The temporary keychain could not be made."
    # Without this it could lock itself and ask for its password.
    keychain_command "set-keychain-settings $(quoted "$keychain")" || fail "The temporary keychain could not be set up."
    keychain_command "unlock-keychain -p $password $(quoted "$keychain")" || fail "The temporary keychain could not be opened."
    keychain_command "import $(quoted "$file") -k $(quoted "$keychain") -f pkcs12 -P $(quoted "$p12_password") -T /usr/bin/codesign -T /usr/bin/productsign" ||
        fail "The certificates could not be read. Is their password the right one?"
    rm "$file"
    keychain_command "set-key-partition-list -S apple-tool:,apple: -s -k $password $(quoted "$keychain")" ||
        fail "The signing programs did not get access to the keys."
    # Apple's public certificate between the two and Apple's root. This does not make macOS trust anything more.
    # The file of the owner may have it too, and macOS refuses to add it twice.
    local between="$scripts/../Installer/DeveloperIDG2CA.cer" fingerprint
    fingerprint="$(shasum -a 256 "$between" | cut -d ' ' -f 1 | tr a-f A-F)"
    limited security find-certificate -a -Z -p "$keychain" < /dev/null > "$folder/certificates" 2>&1 ||
        fail "The certificates in the temporary keychain could not be listed."
    if ! grep -qF "$fingerprint" "$folder/certificates"; then
        limited security import "$between" -k "$keychain" < /dev/null > "$folder/output" 2>&1 ||
            fail "Apple's intermediate certificate could not be added."
    fi
    limited security find-identity "$keychain" < /dev/null > "$folder/output" 2>&1 || fail "The temporary keychain could not be read."
    identities="$(grep -oE '[0-9A-F]{40} "Developer ID (Application|Installer): .*"' "$folder/output" | sort -u)" ||
        fail "The file has no Developer ID certificate with its key."
    for kind in Application Installer; do
        [[ "$(grep -c "\"Developer ID $kind: " <<< "$identities")" == 1 ]] ||
            fail "The file must have exactly one Developer ID $kind certificate with its key."
        # The one with this key. The file may also have an older one of the same name, without a key.
        fingerprint="$(sed -nE "s/^([0-9A-F]{40}) \"Developer ID $kind: .*/\1/p" <<< "$identities")"
        sed -n "/^SHA-1 hash: $fingerprint/,/^-----END/p" "$folder/certificates" | openssl x509 -noout -checkend 0 > /dev/null ||
            fail "The Developer ID $kind certificate has expired."
    done
    application="$(sed -nE 's/^([0-9A-F]{40}) "Developer ID Application: .*/\1/p' <<< "$identities")"
    installer="$(sed -nE 's/^[0-9A-F]{40} "(Developer ID Installer: .*)"$/\1/p' <<< "$identities")"

    # The signing programs find the certificate in between through trustd, and only in the keychains of this list. GitHub's
    # machine has Apple's in its System keychain too, but no release should depend on that. A trustd that ran before
    # misses every change of the list until it is restarted. killall reaches only the one of this user, and macOS starts it
    # again. Deleting the keychain takes it off the list.
    [[ "$machine" == github-hosted ]] || return 0
    limited security list-keychains -d user -s "$keychain" "${keychains[@]}" < /dev/null || fail "The list of keychains could not be changed."
    limited killall trustd < /dev/null || echo "trustd was not restarted, so a certificate up to the root could be missing. The signing shows it."
    background sleep "$trustd_pause"
}

sign() {
    local what="$1" package="$2" signed="$3" machine="${4-none}" timestamp=--timestamp
    [[ "$machine/${GITHUB_ACTIONS:-}/${RUNNER_ENVIRONMENT:-}" == github-hosted/true/github-hosted ||
        ( "$machine" == none && "${GITHUB_JOB:-}" != sign ) ]] || fail "This needs github-hosted, and GitHub's own machine."
    [[ "${SIGN_WITHOUT_TIMESTAMP:-}" != yes ]] || timestamp=--timestamp=none
    local signing_pause trustd_pause attempt="$folder/attempt/file"
    signing_pause="$(seconds SIGNING_PAUSE 10s)"
    trustd_pause="$(seconds TRUSTD_PAUSE 2s)"
    [[ ! -e "$signed" ]] || fail "$signed exists already."
    start
    open_keychain

    umask 022
    local parts="$folder/product/gather-windows.pkg" root="$folder/root" path=./usr/local/bin/gather-windows
    pkgutil --expand "$package" "$folder/product"
    mkdir "$root"
    (cd "$root" && gunzip -c "$parts/Payload" | cpio -idm --quiet)
    signature "$root/$path" "${CODESIGN:-codesign}" --force --options runtime "$timestamp" \
        --identifier com.summitcodeworks.omnispacewm.gather-windows --keychain "$keychain" --sign "$application" "$attempt" ||
        fail "The program could not be signed."
    mv -f "$attempt" "$root/$path"

    # The package again, as make-package.sh does it. Only the program and its size and checksum are new.
    # PackageInfo keeps the size before signing, which macOS uses only to see whether there is enough space.
    local sum size
    read -r sum size _ < <(cksum "$root/$path")
    lsbom "$parts/Bom" | awk -F '\t' -v OFS='\t' -v path="$path" -v size="$size" -v sum="$sum" \
        '$1 == path { $4 = size; $5 = sum } { print }' > "$folder/list"
    rm "$parts/Bom" "$parts/Payload"
    mkbom -i "$folder/list" "$parts/Bom"
    (cd "$root" && find . | sort | cpio -o --quiet --format odc -R 0:0 | gzip -9n) > "$parts/Payload"
    pkgutil --flatten "$folder/product" "$folder/unsigned.pkg"
    if [[ "$what" == program ]]; then
        mv "$folder/unsigned.pkg" "$signed"
        return
    fi

    signature "" "${PRODUCTSIGN:-productsign}" "$timestamp" --keychain "$keychain" --sign "$installer" \
        "$folder/unsigned.pkg" "$attempt" || fail "The package could not be signed."
    # Only a warning for productsign, but macOS can refuse such a package later.
    ! grep -qi "unable to build chain" "$folder/output" || fail "The signature of the package lacks a certificate up to Apple's root."
    mv "$attempt" "$signed"
    echo "Signed the program and the package."
}

notarize() {
    local package="$1" key="$folder/notary.p8" id status try submit_limit wait_limit answer_limit pause
    submit_limit="$(seconds NOTARY_SUBMIT 10m)"
    wait_limit="$(seconds NOTARY_WAIT 30m)"
    answer_limit="$(seconds NOTARY_ANSWER 1m)"
    pause="$(seconds STAPLE_PAUSE 15s)"
    # Words, not one name.
    local notarytool=(${NOTARYTOOL:-xcrun notarytool}) stapler=(${STAPLER:-xcrun stapler})
    [[ -n "${NOTARY_KEY_P8:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]] || fail "The key for Apple or one of its IDs is missing."
    start
    # The two IDs only name the key and are useless without it. notarytool takes them in no other way.
    local login=(--key "$key" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
    printf '%s\n' "$NOTARY_KEY_P8" > "$key"
    unset NOTARY_KEY_P8 NOTARY_KEY_ID NOTARY_ISSUER_ID

    within "$submit_limit" "${notarytool[@]}" submit "$package" "${login[@]}" --output-format json < /dev/null > "$folder/answer" ||
        { cat "$folder/answer"; fail "The package could not be sent to Apple in time, or Apple refused to take it."; }
    id="$(jq -r .id "$folder/answer")"
    [[ "$id" =~ ^[0-9a-fA-F-]{36}$ ]] || fail "Apple gave no number for the submission."
    echo "Sent to Apple as $id. Waiting up to ${NOTARY_WAIT:-30m}."
    # Its exit status is not used, because it does not tell a refusal from a wait that was too short.
    # It ends by itself after the wait. If it hangs, it gets the time of one more answer.
    within $((wait_limit + answer_limit)) "${notarytool[@]}" wait "$id" "${login[@]}" --timeout "${wait_limit}s" \
        --output-format json < /dev/null || true
    within "$answer_limit" "${notarytool[@]}" info "$id" "${login[@]}" --output-format json < /dev/null > "$folder/answer" ||
        fail "Apple did not say what became of $id."
    status="$(jq -r .status "$folder/answer")"
    [[ "$status" != "In Progress" ]] || fail "Apple had no result after ${NOTARY_WAIT:-30m}. Run the job again later, or make NOTARY_WAIT longer."
    within "$answer_limit" "${notarytool[@]}" log "$id" "${login[@]}" < /dev/null > "$folder/log" || echo "Apple's log could not be read."
    rm "$key"
    if [[ "$status" != Accepted ]]; then
        cat "$folder/log"
        fail "Apple did not accept the package: $status. Its log is above."
    fi
    jq -r '.issues // [] | .[] | "Apple accepted it, but says: \(.severity): \(.path): \(.message)"' "$folder/log" || true
    # Apple's servers can need a moment before they give out the answer.
    for ((try = 1; ; try++)); do
        ! within "$answer_limit" "${stapler[@]}" staple "$package" < /dev/null || break
        ((try < ${STAPLE_TRIES:-5})) || fail "Apple accepted the package, but its answer could not be attached."
        background sleep "$pause"
    done
    echo "Apple accepted the package, and the answer is attached."
}

case "${1:-}" in
    sign | program) sign "$@" ;;
    notarize) notarize "$2" ;;
    clean) clean ;;
    *) fail "Unknown command: ${1:-none}" ;;
esac
