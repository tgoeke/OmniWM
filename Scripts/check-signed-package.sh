#!/bin/bash
# Asks macOS about a finished package, as it does for a downloaded one. It installs nothing, and needs the network.
# Usage: check-signed-package.sh PACKAGE
set -euo pipefail
package="$1"
# What the instructions ask before a removal.
question="$(sed -nE "s/^ +(codesign .+) \/usr\/local\/bin\/gather-windows$/\1/p" "$(dirname "$0")/../Installer/Instructions.txt")"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT

fail() {
    echo "::error::The finished package: $1"
    exit 1
}
# Usage: has TEXT WHAT   Looks in $answer, which is not printed, because it has the name on the certificate.
has() { [[ "$answer" == *"$1"* ]] || fail "$2"; }

answer="$(pkgutil --check-signature "$package" 2>&1)" || fail "it has no valid signature."
has "Status: signed by a developer certificate issued by Apple for distribution" "it is not signed with a Developer ID."
has "Developer ID Installer: " "it is not signed with a Developer ID Installer certificate."
has "Developer ID Certification Authority" "the certificate between Apple's root and the signature is missing."
has "Apple Root CA" "the signature does not lead to Apple's root."
has "Signed with a trusted timestamp on: " "its signature has no secure timestamp."
has "Notarization: trusted by the Apple notary service" "pkgutil does not call it notarized."
echo "- Signed with a Developer ID, with a secure timestamp"

pkgutil --expand-full "$package" "$folder/content"
programs="$(find "$folder/content" -type f -path '*/usr/local/bin/*')"
[[ -n "$programs" ]] || fail "it has no program."
while IFS= read -r program; do
    codesign --verify --strict -R='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13]' \
        "$program" 2> /dev/null || fail "the program in it is not signed with a Developer ID."
    [[ -n "$question" ]] && eval "$question \"\$program\"" 2> /dev/null || fail "the instructions take its program for another one."
    answer="$(codesign -dvv "$program" 2>&1)"
    has $'\nTimestamp=' "the signature of the program has no secure timestamp."
    has "(runtime)" "the program does not use the hardened runtime."
done <<< "$programs"
echo "- The program in it too, with the hardened runtime"

xcrun stapler validate -q "$package" || fail "Apple's answer is not attached to it."
echo "- Apple's answer is attached"

# The command of INSTALL.md. If the checks of macOS are turned off on this Mac, it accepts everything, but still
# names the rule that fits, so the rule is what counts.
answer="$(spctl --assess --verbose --type install "$package" 2>&1)" || fail "macOS does not accept it."
has ": accepted" "macOS does not accept it."
has "source=Notarized Developer ID" "macOS does not accept it as notarized."
[[ "$answer" != *override=* ]] || echo "::warning::The checks of macOS are turned off on this machine."
echo "- macOS accepts it as notarized"
