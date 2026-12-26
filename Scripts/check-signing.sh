#!/bin/bash
# Tries sign-package.sh and compare-packages.sh with certificates made for this test, in a temporary keychain.
# Run `make check` first, because this takes its package. Nothing here opens a dialog, or uses a key of yours.
# It signs only the program, because productsign wants a certificate that macOS trusts. With `full` it makes macOS trust
# one, and signs the package too. That works only on GitHub's machine, which is thrown away.
# Usage: check-signing.sh [full] [PACKAGE]
#
# SIGNING_LIMIT   For each command that could wait for a person. Default: 20s
# TRUST_WAIT      How long GitHub's machine may take until it signs with the new root. Default: 2m
# TRUST_PAUSE     Between two tries of that. Default: 1s
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/github-mac.sh
full=no
if [[ "${1:-}" == full ]]; then
    is_github_mac || { echo "FAILED: full is only for a machine that GitHub throws away, because it changes what macOS trusts" >&2; exit 1; }
    full=yes
    shift
fi
tested="${1:-.build/package-check/.build/package/gather-windows-$(< VERSION).pkg}"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
# Also reachable if the system has another one first.
openssl=/usr/bin/openssl
export SIGN_WITHOUT_TIMESTAMP=yes SIGNING_LIMIT="${SIGNING_LIMIT:-20s}" SIGNING_FOLDER="$folder/signing-keys"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

[[ -e "$tested" ]] || fail "$tested is missing. Run make check first."
# Usage: seconds NAME DEFAULT   Turns a setting like 2m into seconds.
seconds() {
    local text="${!1:-$2}"
    [[ "$text" =~ ^([1-9][0-9]*)([sm])$ ]] || fail "$1 must be like 2m or 45s, not $text."
    if [[ "${BASH_REMATCH[2]}" == m ]]; then echo $((BASH_REMATCH[1] * 60)); else echo "${BASH_REMATCH[1]}"; fi
}
limit="$(seconds SIGNING_LIMIT 20s)"
trust_wait="$(seconds TRUST_WAIT 2m)"
trust_pause="$(seconds TRUST_PAUSE 1s)"
limited() { perl -e 'alarm shift; exec @ARGV' "$limit" "$@" < /dev/null; }
all_keychains() { security list-keychains; security default-keychain; }
all_keychains > "$folder/keychains"

# The certificates: a root, one in between, and two for signing. As with Apple's, each of the first two has its own key,
# and each names the key above it. The two for signing share a key, because openssl puts only one into a file.
cat > "$folder/openssl.cnf" <<CONFIG
[ca]
default_ca = test
[test]
database = $folder/index
serial = $folder/serial
new_certs_dir = $folder
default_md = sha256
policy = name
[req]
distinguished_name = name
[name]
commonName = optional
[root]
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
[intermediate]
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
[Application]
basicConstraints = critical, CA:FALSE
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
[Installer]
basicConstraints = critical, CA:FALSE
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, 1.2.840.113635.100.4.13
CONFIG
ssl() { "$openssl" "$@" < /dev/null > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "openssl $1"; }; }
name() { echo "/CN=Developer ID $1: Throwaway Test (TEST000000)"; }
# Usage: certificate KIND FILE SUBJECT KEY ISSUER ISSUER-KEY SERIAL   KIND is a part of the settings above.
certificate() {
    ssl req -new -key "$folder/$4" -subj "$3" -config "$folder/openssl.cnf" -out "$folder/request"
    ssl x509 -req -in "$folder/request" -CA "$folder/$5" -CAkey "$folder/$6" -set_serial "$7" -days 2 \
        -extfile "$folder/openssl.cnf" -extensions "$1" -out "$folder/$2"
}
# Usage: key_id FILE Subject|Authority   The identifier of its key, or of the key above it. Fails if it has none.
key_id() { "$openssl" x509 -in "$folder/$1" -noout -text | grep -A 1 "X509v3 $2 Key Identifier" | grep -oE '([0-9A-F]{2}:){19}[0-9A-F]{2}'; }
# Usage: is_below FILE ISSUER   The certificate must name the key of its issuer, and have another one.
is_below() {
    local own named above
    own="$(key_id "$1" Subject)" || fail "$1 has no identifier of its key"
    named="$(key_id "$1" Authority)" || fail "$1 does not name the key above it"
    above="$(key_id "$2" Subject)" || fail "$2 has no identifier of its key"
    [[ "$named" == "$above" ]] || fail "$1 names another key than that of $2"
    [[ "$own" != "$above" ]] || fail "$1 and $2 share a key"
}
for key in root-key intermediate-key leaf trial-intermediate-key trial-key; do ssl genrsa -out "$folder/$key" 2048; done
ssl req -x509 -new -key "$folder/root-key" -days 2 -subj "/CN=Throwaway Root" -config "$folder/openssl.cnf" \
    -extensions root -out "$folder/root"
certificate intermediate intermediate "/CN=Throwaway Intermediate" intermediate-key root root-key 2
certificate Application Application "$(name Application)" leaf intermediate intermediate-key 3
certificate Installer Installer "$(name Installer)" leaf intermediate intermediate-key 4
# For the trial on GitHub. Only the root is the same, so macOS cannot know the certificates above from the trial.
certificate intermediate trial-intermediate "/CN=Throwaway Trial Intermediate" trial-intermediate-key root root-key 6
certificate Application trial "/CN=Throwaway Trial" trial-key trial-intermediate trial-intermediate-key 7
# Also on your own Mac, which does not sign with this chain.
for pair in "Application intermediate" "Installer intermediate" "trial trial-intermediate"; do
    ssl verify -CAfile "$folder/root" -untrusted "$folder/${pair#* }" "$folder/${pair% *}"
    is_below ${pair% *} ${pair#* }
    is_below ${pair#* } root
done
[[ "$(key_id trial-intermediate Subject)" != "$(key_id intermediate Subject)" ]] || fail "the trial uses the certificate in between of the test"
if [[ $full == no ]]; then
    for kind in Application Installer; do
        ssl req -x509 -new -key "$folder/leaf" -days 2 -subj "$(name $kind)" -config "$folder/openssl.cnf" -extensions $kind \
            -out "$folder/$kind"
    done
fi
# Usage: bundle FILE CERTIFICATE ...   The first one must be of the key.
password='a "long\ pass'\''word$1'
bundle() {
    local file="$1" first="$2" others=()
    shift 2
    if [[ $# -gt 0 ]]; then
        cat "$@" > "$folder/others"
        others=(-certfile "$folder/others")
    fi
    ssl pkcs12 -export -inkey "$folder/leaf" -in "$first" ${others[@]+"${others[@]}"} -out "$file" -passout "pass:$password"
}
both=("$folder/Application" "$folder/Installer")
[[ $full == no ]] || both+=("$folder/intermediate")
bundle "$folder/both.p12" "${both[@]}"

nothing_left() {
    [[ ! -e "$SIGNING_FOLDER" ]] || fail "the folder with the keys is left"
    all_keychains | diff "$folder/keychains" - || fail "the list of keychains or the default one changed"
    ! grep -qE 'Throwaway Test|TEST000000|BEGIN|long' "$folder/said" || fail "it printed a name or a secret"
}
# Usage: signs FILE PASSWORD ARGUMENTS   Keeps what the script says. Whatever happens, nothing may be left.
signs() {
    local status=0 file="$1" word="$2"
    shift 2
    DEVELOPER_ID_P12_BASE64="$(base64 -i "$file")" DEVELOPER_ID_P12_PASSWORD="$word" \
        Scripts/sign-package.sh "$@" > "$folder/said" 2>&1 < /dev/null || status=$?
    nothing_left
    return "$status"
}
refuses() {
    local text="$1"
    shift
    if signs "$@" program "$tested" "$folder/refused.pkg"; then fail "it signed, and should have said: $text"; fi
    grep -qF "$text" "$folder/said" || { cat "$folder/said" >&2; fail "it did not say: $text"; }
    [[ ! -e "$folder/refused.pkg" ]] || fail "it left a package: $text"
}

echo "- Bad certificates are refused, and nothing is left"
refuses "Is their password the right one?" "$folder/both.p12" wrong
refuses "The certificates or their password are missing." "$folder/both.p12" ""
bundle "$folder/one.p12" "$folder/Application"
refuses "exactly one Developer ID Installer certificate" "$folder/one.p12" "$password"
# `openssl req` cannot make one that has expired.
: > "$folder/index"
echo 05 > "$folder/serial"
ssl req -new -key "$folder/leaf" -subj "$(name Installer)" -config "$folder/openssl.cnf" -out "$folder/request"
ssl ca -batch -selfsign -keyfile "$folder/leaf" -config "$folder/openssl.cnf" -extensions Installer -notext \
    -startdate 200101000000Z -enddate 210101000000Z -in "$folder/request" -out "$folder/expired"
bundle "$folder/expired.p12" "$folder/Application" "$folder/expired"
refuses "The Developer ID Installer certificate has expired." "$folder/expired.p12" "$password"

content() { pkgutil --expand-full "$1" "$2"; }
content "$tested" "$folder/content"
says="$(Scripts/without-windows.sh "$folder/content/gather-windows.pkg/Payload/usr/local/bin/gather-windows" --version)"
[[ "$says" =~ ^gather-windows\ ([0-9.]+)\ \(commit\ ([0-9a-f]{9})\)$ ]] || fail "the package to test says: $says"
source=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}")

# Deleting a keychain also takes it off the list, but the list is put back even if that fails.
end_trial() {
    [[ ! -e "$folder/list-changed" ]] || limited security list-keychains -d user -s "${keychains[@]}" || true
    [[ ! -e "$trial" ]] || limited security delete-keychain "$trial" > /dev/null || true
}
# Usage: soon COMMAND   Like `limited`, but it also ends with the time of the trial.
soon() {
    local left=$((until - SECONDS))
    ((left < limit)) || left=$limit
    ((left > 0)) || left=1
    perl -e 'alarm shift; exec @ARGV' "$left" "$@" < /dev/null
}
# Only with `full`. Makes macOS trust the root, and waits until it does and codesign finds a whole chain. The chain of an
# earlier test broke because its root and intermediate certificate shared a key and had no identifiers, and waiting did not
# help. So the wait is only a precaution. It signs a copy of a program of macOS, with certificates and a keychain of its
# own, so a mistake in sign-package.sh cannot show up here.
trust_root() {
    local identity said="$folder/trial-said" started=$SECONDS status=0 trusts finds trusted_after="" found_after="" missing left
    # It can wait for a person after it added the root, so its status decides nothing. The tries below do.
    limited sudo -n security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$folder/root" || status=$?
    echo "  The root was added after $((SECONDS - started)) s, with status $status."

    trial="$folder/trial.keychain-db"
    trap 'end_trial; rm -rf "$folder"' EXIT
    ssl pkcs12 -export -inkey "$folder/trial-key" -in "$folder/trial" -certfile "$folder/trial-intermediate" \
        -out "$folder/trial.p12" -passout pass:trial
    limited security create-keychain -p trial "$trial"
    limited security set-keychain-settings "$trial"
    limited security unlock-keychain -p trial "$trial"
    limited security import "$folder/trial.p12" -k "$trial" -f pkcs12 -P trial -T /usr/bin/codesign > /dev/null
    limited security set-key-partition-list -S apple-tool:,apple: -s -k trial "$trial" > /dev/null
    limited security find-identity "$trial" > "$said" 2>&1 || { cat "$said" >&2; fail "the keychain of the trial could not be read"; }
    [[ "$(< "$said")" =~ [0-9A-F]{40} ]] || { cat "$said" >&2; fail "the keychain of the trial has no key"; }
    identity="${BASH_REMATCH[0]}"
    read_keychains "$folder/list" || { cat "$folder/list" >&2; fail "the list of keychains could not be read, so it was not changed"; }
    touch "$folder/list-changed"
    limited security list-keychains -d user -s "$trial" "${keychains[@]}"

    started=$SECONDS until=$((SECONDS + trust_wait))
    while true; do
        trusts=no finds=no
        echo "security verify-cert:" > "$said"
        ! soon security verify-cert -c "$folder/trial" -c "$folder/trial-intermediate" -p codeSign -k "$trial" >> "$said" 2>&1 || trusts=yes
        echo "codesign:" >> "$said"
        cp /bin/echo "$folder/trial-program"
        if soon codesign --force --timestamp=none --keychain "$trial" --sign "$identity" "$folder/trial-program" >> "$said" 2>&1 &&
            soon codesign -dvv "$folder/trial-program" >> "$said" 2>&1 && grep -qx "Authority=Throwaway Root" "$said"; then
            finds=yes
        fi
        [[ $trusts == no || -n "$trusted_after" ]] || trusted_after="$((SECONDS - started)) s"
        [[ $finds == no || -n "$found_after" ]] || found_after="$((SECONDS - started)) s"
        [[ $trusts$finds != yesyes ]] || break
        if ((SECONDS >= until)); then
            cat "$said" >&2
            echo "  First trust after: ${trusted_after:-never}. First whole chain after: ${found_after:-never}." >&2
            missing="macOS does not trust the root, and codesign does not find the whole chain"
            [[ $trusts == no ]] || missing="macOS trusts the root, but codesign does not find the whole chain"
            [[ $finds == no ]] || missing="codesign finds the whole chain, but macOS does not trust the root"
            fail "after $trust_wait s, $missing. sign-package.sh was not tried yet."
        fi
        left=$((until - SECONDS))
        sleep "$((trust_pause < left ? trust_pause : left))"
    done
    echo "  macOS trusts the root after $trusted_after, and codesign finds the whole chain after $found_after."
    end_trial
    trap 'rm -rf "$folder"' EXIT
    all_keychains | diff "$folder/keychains" - || fail "the trial changed the list of keychains or the default one"
}
if [[ $full == yes ]]; then
    echo "- This machine trusts the root of the test"
    trust_root
    # Before anything else is signed with these certificates, so that macOS cannot know them already.
    if (export RUNNER_ENVIRONMENT="" SIGNING_PAUSE=1s; signs "$folder/both.p12" "$password" program "$tested" "$folder/unlisted.pkg"); then
        echo "  codesign also finds the chain without the list of keychains, so this run does not show that the list is needed."
    else
        nothing_left
        grep -q "macOS did not find every certificate up to the root" "$folder/said" ||
            { cat "$folder/said" >&2; fail "without the list, something else failed"; }
        echo "  Without its keychain on the list, codesign does not find the chain."
    fi
fi

echo "- The program is signed, and nothing else in the package changes"
signed="$folder/signed.pkg"
signs "$folder/both.p12" "$password" program "$tested" "$signed" || { cat "$folder/said" >&2; fail "the program was not signed"; }
Scripts/compare-packages.sh "$tested" "$signed" "${source[@]}"

program=usr/local/bin/gather-windows
content "$signed" "$folder/signed-content"
cp "$folder/signed-content/gather-windows.pkg/Payload/$program" "$folder/signed-program"
# The signature must hold these certificates, and no others.
expected=(Application)
[[ $full == no ]] || expected+=(intermediate root)
limited codesign -d --extract-certificates="$folder/in-program-" "$folder/signed-program" 2> "$folder/output" ||
    { cat "$folder/output" >&2; fail "the certificates of the program could not be read"; }
for ((i = 0; i < ${#expected[@]}; i++)); do
    ssl x509 -in "$folder/${expected[i]}" -outform der -out "$folder/der"
    cmp -s "$folder/der" "$folder/in-program-$i" || fail "certificate $i of the program is not: ${expected[i]}"
done
[[ ! -e "$folder/in-program-$i" ]] || fail "the program has more certificates"
# Usage: variant FROM TO COMMAND [list]   Makes a package after COMMAND changed something in its folder. With `list`,
# the list of the package gets the new checksum of the program too.
variant() {
    local parts="$folder/variant/gather-windows.pkg"
    rm -rf "$folder/variant" "$folder/files"
    pkgutil --expand "$1" "$folder/variant"
    mkdir "$folder/files"
    (cd "$folder/files" && gunzip -c "$parts/Payload" | cpio -idm --quiet && eval "$3")
    if [[ "${4:-}" == list ]]; then
        lsbom "$parts/Bom" | awk -F '\t' -v OFS='\t' -v sum="$(cksum < "$folder/files/$program" | cut -d ' ' -f 1)" \
            '$1 == "./usr/local/bin/gather-windows" { $5 = sum } { print }' > "$folder/list"
        rm "$parts/Bom"
        mkbom -i "$folder/list" "$parts/Bom"
    fi
    (cd "$folder/files" && find . | sort | cpio -o --quiet --format odc -R 0:0 | gzip -9n) > "$parts/Payload"
    pkgutil --flatten "$folder/variant" "$2"
}
differs() {
    local output
    if output="$(Scripts/compare-packages.sh "$1" "$2" "${source[@]}" 2>&1)"; then fail "the comparison did not see: $3"; fi
    [[ "$output" == *"$3"* ]] || fail "the comparison said: $output, and not: $3"
}
echo "- A signature that fails once is tried again, and only once"
# They change or leave a file, as a program does that is stopped halfway. `always` is for a server that stays away.
export SIGNING_PAUSE=1s TRIES="$folder/tries"
cat > "$folder/stand-in" <<'STAND_IN'
#!/bin/bash
echo try >> "$TRIES"
for file in "$@"; do :; done
[[ "$(cat "$file" 2> /dev/null | tail -c 7)" != partial ]] || { echo "the first try is still there"; exit 1; }
if [[ "$(basename "$0")" == always* || "$(wc -l < "$TRIES")" -eq 1 ]]; then
    printf partial >> "$file"
    printf partial > "$(dirname "$file")/other"
    echo 'Warning: unable to build chain to self-signed root for signer "Developer ID Application: Throwaway Test (TEST000000)"'
    echo "The timestamp service is not available. Developer ID Installer: Throwaway Test (TEST000000)"
    exit 1
fi
[[ "$(basename "$0")" == *-program ]] || { cp "${@: -2:1}" "$file"; exit; }
exec /usr/bin/codesign "$@"
STAND_IN
chmod +x "$folder/stand-in"
for name in once-program once-package always-program always-package; do cp "$folder/stand-in" "$folder/$name"; done
tried() { [[ "$(($(wc -l < "$TRIES")))" == "$1" ]] || fail "$2: $(($(wc -l < "$TRIES"))) tries"; rm "$TRIES"; }
# In a subshell, so that the setting ends with it.
sign_with() { export "${1?}"; shift; signs "$folder/both.p12" "$password" "$@"; }
(sign_with CODESIGN="$folder/once-program" program "$tested" "$folder/again.pkg") || { cat "$folder/said" >&2; fail "no second try"; }
tried 2 "the program, once"
Scripts/compare-packages.sh "$tested" "$folder/again.pkg" "${source[@]}"
# This stand-in only copies the package, so it needs no trust.
(sign_with PRODUCTSIGN="$folder/once-package" sign "$tested" "$folder/copied.pkg") || { cat "$folder/said" >&2; fail "no second try"; }
tried 2 "the package, once"
Scripts/compare-packages.sh "$tested" "$folder/copied.pkg" "${source[@]}"
for kind in "CODESIGN program" "PRODUCTSIGN package"; do
    if (sign_with "${kind% *}=$folder/always-${kind#* }" sign "$tested" "$folder/never.pkg"); then fail "a failed signature counts"; fi
    # Again, because a failure of the test itself inside the parentheses looks like the expected one.
    nothing_left
    grep -q "The ${kind#* } could not be signed" "$folder/said" || { cat "$folder/said" >&2; fail "it did not say what failed"; }
    grep -q "macOS did not find every certificate up to the root" "$folder/said" || fail "it did not say that the chain is missing"
    [[ ! -e "$folder/never.pkg" ]] || fail "it left a package"
    tried 2 "the ${kind#* }, always"
done
for name in SIGN_WITHOUT_TIMESTAMP CODESIGN PRODUCTSIGN NOTARYTOOL STAPLER; do
    output="$(env -u SIGN_WITHOUT_TIMESTAMP GITHUB_JOB=sign "$name=$folder/once-program" Scripts/sign-package.sh clean 2>&1)" &&
        fail "a release accepts $name"
    [[ "$output" == *"$name is only for tests"* && ! -e "$TRIES" ]] || fail "$name: $output"
done

# As if the owner exported Apple's certificate too. Without it, the script adds its own.
ssl x509 -inform der -in Installer/DeveloperIDG2CA.cer -out "$folder/between"
bundle "$folder/between.p12" "${both[@]}" "$folder/between"
signs "$folder/between.p12" "$password" program "$tested" "$folder/between.pkg" ||
    { cat "$folder/said" >&2; fail "Apple's certificate in the file of the owner stopped the signing"; }

echo "- The comparison sees every other change"
variant "$tested" "$folder/code.pkg" "printf X | dd of=$program bs=1 seek=500000 conv=notrunc 2> /dev/null"
differs "$folder/code.pkg" "$signed" "the code changed"
# The size in memory of another part, which is a number like the one that may differ. __DATA_CONST follows __TEXT.
offset="$(perl -e 'local $/; open(my $f, "<:raw", $ARGV[0]); my $all = <$f>; print index($all, "__DATA_CONST") + 24' \
    "$folder/content/gather-windows.pkg/Payload/$program")"
variant "$tested" "$folder/memory.pkg" "printf '\\001' | dd of=$program bs=1 seek=$((offset + 1)) conv=notrunc 2> /dev/null"
differs "$folder/memory.pkg" "$signed" "the code changed"
# One page more for the signature than it needs. No number there changes but this one.
page="$(perl -e 'local $/; open(my $f, "<:raw", $ARGV[0]); my $all = <$f>; my $place = index($all, "__LINKEDIT") + 24;
    print $place, " ", unpack("Q<", substr($all, $place, 8)) + 0x4000' "$folder/signed-program")"
variant "$signed" "$folder/page.pkg" \
    "perl -e 'open(my \$f, \"+<:raw\", \$ARGV[0]); seek(\$f, ${page% *}, 0); print \$f pack(\"Q<\", ${page#* })' $program" list
differs "$tested" "$folder/page.pkg" "bytes of memory, and the signature needs"
variant "$tested" "$folder/text.pkg" "echo more >> usr/local/share/doc/gather-windows/LICENSE"
differs "$folder/text.pkg" "$signed" "a document changed"
variant "$tested" "$folder/mode.pkg" "chmod 700 $program"
differs "$folder/mode.pkg" "$signed" "the payload of the package changed"
variant "$tested" "$folder/file.pkg" "touch usr/local/bin/other"
differs "$folder/file.pkg" "$signed" "the payload of the package changed"
variant "$signed" "$folder/sum.pkg" "codesign -f -s - -i omnipark.gather-windows $program 2> /dev/null"
differs "$tested" "$folder/sum.pkg" "the size or checksum"
differs "$tested" "$tested" "not limited by the hardened runtime, or has no certificate"
right=("${source[@]}")
source[1]=000000000
differs "$tested" "$signed" "the program says"
source=("${right[@]}")

echo "- macOS does not take it for a package of a known developer"
if output="$(Scripts/check-signed-package.sh "$signed")"; then fail "the last check accepted it"; fi
[[ "$output" == *"it has no valid signature"* ]] || fail "the last check said: $output"

if [[ $full == yes ]]; then
    echo "- The package is signed with every certificate up to the root"
    signs "$folder/both.p12" "$password" sign "$tested" "$folder/whole.pkg" || { cat "$folder/said" >&2; fail "the package was not signed"; }
    status=0
    limited pkgutil --check-signature "$folder/whole.pkg" > "$folder/report" 2>&1 || status=$?
    # Everything, because only GitHub can show it. The names in it are those of this test.
    cat "$folder/report"
    echo "  pkgutil ended with status $status."
    # pkgutil has three such verdicts, and its manual does not say which one a root gets that was added by hand.
    grep -qE '^ *Status: signed by a certificate trusted (on this system|by macOS|for current user)' "$folder/report" && [[ $status == 0 ]] ||
        fail "macOS does not trust the signature of the package"
    for certificate in "1. Developer ID Installer: Throwaway Test" "2. Throwaway Intermediate" "3. Throwaway Root"; do
        grep -qF "$certificate" "$folder/report" || fail "the signature of the package lacks: $certificate"
    done
    Scripts/compare-packages.sh "$tested" "$folder/whole.pkg" "${source[@]}"
    # Removing it would open a dialog that nobody can answer. Its key is deleted with the folder.
    echo "  The throwaway root stays trusted until GitHub deletes this machine."
else
    echo "- Not run here: signing the package itself. GitHub does it."
fi
echo "The signing works with certificates made for this test, and nothing of it is left"
