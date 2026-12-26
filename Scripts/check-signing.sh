#!/bin/bash
# Tries sign-package.sh and compare-packages.sh with certificates made for this test, in a temporary keychain.
# Run `make check` first, because this takes its package. Nothing here opens a dialog, or uses a key of yours.
# It signs only the program, because productsign wants a certificate that macOS trusts. Nothing here makes macOS trust one.
# check.yml does that on GitHub's machine, between the other two forms, and `full` then signs the package too.
# Usage: check-signing.sh [PACKAGE]
#        check-signing.sh certificates FOLDER                   only makes the certificates, in a new FOLDER
#        check-signing.sh full github-hosted FOLDER [PACKAGE]   uses a copy of them. Only with GitHub's two variables
#
# SIGNING_LIMIT   For each command that could wait for a person. Default: 20s
set -euo pipefail
cd "$(dirname "$0")/.."
full=no machine=() folder=""
if [[ "${1:-}" == certificates ]]; then
    mkdir -m 700 "${2:?}"
    folder="$(cd "$2" && pwd)"
elif [[ "${1:-}" == full ]]; then
    [[ "${2:-}/${GITHUB_ACTIONS:-}/${RUNNER_ENVIRONMENT:-}" == github-hosted/true/github-hosted ]] || { echo "FAILED: full is only for a github-hosted machine, because it changes the list of keychains" >&2; exit 1; }
    full=yes machine=(github-hosted) made="${3:?}"
    shift 3
fi
[[ "${1:-}" == certificates ]] || tested="${1:-.build/package-check/.build/package/gather-windows-$(< VERSION).pkg}"
# Only a folder that was made here is deleted.
if [[ -z "$folder" ]]; then
    folder="$(mktemp -d)"
    trap 'rm -rf "${folder:?}"' EXIT
fi
# Also reachable if the system has another one first.
openssl=/usr/bin/openssl
export SIGN_WITHOUT_TIMESTAMP=yes SIGNING_LIMIT="${SIGNING_LIMIT:-20s}" SIGNING_FOLDER="$folder/signing-keys"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

[[ -z "${tested:-}" || -e "$tested" ]] || fail "$tested is missing. Run make check first."
[[ "$SIGNING_LIMIT" =~ ^([1-9][0-9]*)s$ ]] || fail "SIGNING_LIMIT must be like 45s, not $SIGNING_LIMIT."
limit="${BASH_REMATCH[1]}"
limited() { perl -e 'alarm shift; exec @ARGV' "$limit" "$@" < /dev/null; }
all_keychains() { limited security list-keychains && limited security default-keychain; }
all_keychains > "$folder/keychains" || fail "the list of keychains or the default one could not be read"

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
# Usage: certificate KIND SUBJECT KEY ISSUER ISSUER-KEY SERIAL
certificate() {
    ssl req -new -key "$folder/$3" -subj "$2" -config "$folder/openssl.cnf" -out "$folder/request"
    ssl x509 -req -in "$folder/request" -CA "$folder/$4" -CAkey "$folder/$5" -set_serial "$6" -days 2 \
        -extfile "$folder/openssl.cnf" -extensions "$1" -out "$folder/$1"
}
if [[ $full == no ]]; then
    for key in root-key intermediate-key leaf; do ssl genrsa -out "$folder/$key" 2048; done
    ssl req -x509 -new -key "$folder/root-key" -days 2 -subj "/CN=Throwaway Root" -config "$folder/openssl.cnf" \
        -extensions root -out "$folder/root"
    certificate intermediate "/CN=Throwaway Intermediate" intermediate-key root root-key 2
    certificate Application "$(name Application)" leaf intermediate intermediate-key 3
    certificate Installer "$(name Installer)" leaf intermediate intermediate-key 4
else
    cp "$made"/{root,root-key,intermediate,leaf,Application,Installer} "$folder/" || fail "the certificates are missing"
fi
# Also on your own Mac, which does not sign with this chain.
for kind in Application Installer; do ssl verify -CAfile "$folder/root" -untrusted "$folder/intermediate" "$folder/$kind"; done
if [[ -z "${tested:-}" ]]; then
    echo "Made certificates for the test"
    exit
fi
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
        Scripts/sign-package.sh "$@" ${machine[@]+"${machine[@]}"} > "$folder/said" 2>&1 < /dev/null || status=$?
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
echo "unique_subject = no" > "$folder/index.attr"
echo 05 > "$folder/serial"
# The first has the key for signing, and the others are from before a renewal.
for i in {0..20}; do
    key=root-key
    [[ $i != 0 ]] || key=leaf
    ssl req -new -key "$folder/$key" -subj "$(name Installer)" -config "$folder/openssl.cnf" -out "$folder/request"
    ssl ca -batch -selfsign -keyfile "$folder/$key" -config "$folder/openssl.cnf" -extensions Installer -notext \
        -startdate 200101000000Z -enddate 210101000000Z -in "$folder/request" -out "$folder/expired-$i"
done
bundle "$folder/expired.p12" "$folder/Application" "$folder/expired-0"
refuses "The Developer ID Installer certificate has expired." "$folder/expired.p12" "$password"

content() { pkgutil --expand-full "$1" "$2"; }
content "$tested" "$folder/content"
says="$(Scripts/without-windows.sh "$folder/content/gather-windows.pkg/Payload/usr/local/bin/gather-windows" --version)"
[[ "$says" =~ ^gather-windows\ ([0-9.]+)\ \(commit\ ([0-9a-f]{9})\)$ ]] || fail "the package to test says: $says"
# macOS refuses every start of the program here, because a release must not run the file that it is about to publish.
compare() { sandbox-exec -p '(version 1)(allow default)(deny process-exec (regex #"/gather-windows$"))' Scripts/compare-packages.sh "$@"; }

echo "- The program is signed, and nothing else in the package changes"
signed="$folder/signed.pkg"
signs "$folder/both.p12" "$password" program "$tested" "$signed" || { cat "$folder/said" >&2; fail "the program was not signed"; }
compare "$tested" "$signed"

program=usr/local/bin/gather-windows
content "$signed" "$folder/signed-content"
cp "$folder/signed-content/gather-windows.pkg/Payload/$program" "$folder/signed-program"
[[ "$(Scripts/without-windows.sh "$folder/signed-program" --version)" == "$says" ]] || fail "the signed program does not start"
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
    if output="$(compare "$1" "$2" 2>&1)"; then fail "the comparison did not see: $3"; fi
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
compare "$tested" "$folder/again.pkg"
# This stand-in only copies the package, so it needs no trust.
(sign_with PRODUCTSIGN="$folder/once-package" sign "$tested" "$folder/copied.pkg") || { cat "$folder/said" >&2; fail "no second try"; }
tried 2 "the package, once"
compare "$tested" "$folder/copied.pkg"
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

# As if the owner exported Apple's certificate too, and older ones without their key. macOS lists them in a
# random order. With 20 of them, a check of the wrong one is nearly always seen.
ssl x509 -inform der -in Installer/DeveloperIDG2CA.cer -out "$folder/between"
bundle "$folder/between.p12" "${both[@]}" "$folder"/expired-[1-9]* "$folder/between"
signs "$folder/between.p12" "$password" program "$tested" "$folder/between.pkg" ||
    { cat "$folder/said" >&2; fail "another certificate in the file of the owner stopped the signing"; }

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
variant "$signed" "$folder/sum.pkg" "codesign -f -s - -i works.summitcode.omnispacewm.gather-windows $program 2> /dev/null"
differs "$tested" "$folder/sum.pkg" "the size or checksum"
differs "$tested" "$tested" "not limited by the hardened runtime, or has no certificate"
# A codesign that cannot read the special rights must not look like a program without any.
mkdir "$folder/no-rights"
printf '#!/bin/bash\n[[ "$*" != *--entitlements* ]] || exit 1\nexec /usr/bin/codesign "$@"\n' > "$folder/no-rights/codesign"
chmod +x "$folder/no-rights/codesign"
(export PATH="$folder/no-rights:$PATH"; differs "$tested" "$signed" "the special rights of the program could not be read")

echo "- macOS does not take it for a package of a known developer"
if output="$(Scripts/check-signed-package.sh "$signed")"; then fail "the last check accepted it"; fi
[[ "$output" == *"it has no valid signature"* ]] || fail "the last check said: $output"

if [[ $full == yes ]]; then
    echo "- The package is signed with every certificate up to the root"
    signs "$folder/both.p12" "$password" sign "$tested" "$folder/whole.pkg" || { cat "$folder/said" >&2; fail "the package was not signed"; }
    report="$(limited pkgutil --check-signature "$folder/whole.pkg" 2>&1)" || { echo "$report" >&2; fail "macOS does not accept the package"; }
    for text in "Status: signed by a certificate trusted on this system" \
        "1. Developer ID Installer: Throwaway Test" "2. Throwaway Intermediate" "3. Throwaway Root"; do
        [[ "$report" == *"$text"* ]] || { echo "$report" >&2; fail "the signature of the package lacks: $text"; }
    done
    compare "$tested" "$folder/whole.pkg"
    # Removing it would open a dialog that nobody can answer. Its key is deleted with the folder.
    echo "  The throwaway root stays trusted until GitHub deletes this machine."
else
    echo "- Not run here: signing the package itself. GitHub does it."
fi
echo "The signing works with certificates made for this test, and nothing of it is left"
