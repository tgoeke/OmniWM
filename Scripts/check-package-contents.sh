#!/bin/bash
# Checks one package that `make package` made, without installing it. Build the tools first, with `make build`.
# Usage: check-package-contents.sh PACKAGE "0.1.0 (commit 0123456ab)"
set -euo pipefail
package="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
source="$2"
version="${source%% *}"
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
guard="$PWD/Scripts/without-windows.sh"
id=works.summitcode.omnispacewm.gather-windows

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

content="$folder/content"
pkgutil --expand "$package" "$folder/parts"
pkgutil --expand-full "$package" "$content"
info="$content/gather-windows.pkg/PackageInfo"
attribute() { xmllint --xpath "string($1)" "$2"; }

echo "- Only the program, the license and the instructions, all of them of root, and no install script"
cat > "$folder/expected" <<'FILES'
drwxr-xr-x 0 0 .
drwxr-xr-x 0 0 ./usr
drwxr-xr-x 0 0 ./usr/local
drwxr-xr-x 0 0 ./usr/local/bin
-rwxr-xr-x 0 0 ./usr/local/bin/gather-windows
drwxr-xr-x 0 0 ./usr/local/share
drwxr-xr-x 0 0 ./usr/local/share/doc
drwxr-xr-x 0 0 ./usr/local/share/doc/gather-windows
-rw-r--r-- 0 0 ./usr/local/share/doc/gather-windows/Instructions.txt
-rw-r--r-- 0 0 ./usr/local/share/doc/gather-windows/LICENSE
FILES
parts="$folder/parts/gather-windows.pkg"
# The list and the files are written separately. pipefail makes sure that each command worked.
lsbom -p Mugf "$parts/Bom" | awk '{ print $1, $2, $3, $4 }' > "$folder/list" || fail "the list cannot be read"
gunzip -c "$parts/Payload" | cpio -itvn --quiet | awk '{ print $1, $3, $4, $NF }' > "$folder/payload" ||
    fail "the files cannot be read"
diff "$folder/expected" "$folder/list" || fail "the list of the package is not as expected"
diff "$folder/expected" "$folder/payload" || fail "the files of the package are not as expected"
[[ "$(cd "$content" && find . -type f ! -path './gather-windows.pkg/Payload/*' | sort | tr '\n' ' ')" == \
    "./Distribution ./gather-windows.pkg/Bom ./gather-windows.pkg/PackageInfo " ]] || fail "the package has other parts"
[[ "$(xmllint --xpath 'count(//scripts)' "$info")" == 0 ]] || fail "the package runs a script"
documents="$content/gather-windows.pkg/Payload/usr/local/share/doc/gather-windows"
cmp LICENSE "$documents/LICENSE" || fail "another license"
cmp Installer/Instructions.txt "$documents/Instructions.txt" || fail "other instructions"

echo "- A fixed place, and folders that exist stay as they are"
[[ "$(attribute '//pkg-info/@overwrite-permissions' "$info")" == false ]] || fail "it could change folders that exist"
[[ "$(attribute '//pkg-info/@identifier' "$info")" == "$id" ]] || fail "another identifier"
[[ "$(attribute '//pkg-info/@version' "$info")" == "$version" ]] || fail "another version of the package"
[[ "$(attribute '//pkg-info/@install-location' "$info")" == / ]] || fail "another place"
[[ "$(attribute '//pkg-info/@relocatable' "$info")" != true && "$(xmllint --xpath 'count(//relocate/*)' "$info")" == 0 ]] ||
    fail "macOS could install it somewhere else"

echo "- The version and the commit"
program="$content/gather-windows.pkg/Payload/usr/local/bin/gather-windows"
says() {
    local output
    output="$("$guard" "$1" --version 2>&1)" || fail "--version: status $?"
    [[ "$output" == "gather-windows $2" ]] || fail "--version printed: $output, and not: gather-windows $2"
}
says "$program" "$source"
[[ "$(lipo -archs "$program")" == arm64 ]] || fail "the program is for $(lipo -archs "$program")"
codesign --verify --strict "$program" || fail "macOS would not start the program"
[[ "$(codesign -dv "$program" 2>&1)" == *"Identifier=$id"*"(adhoc,runtime)"* ]] ||
    fail "the program has another identifier, or not the limits of a signed release"
# The question of the instructions before the removal. Only a release has the Developer ID that it wants, so
# check-signed-package.sh sees whether that one passes. Status 3 is a clear no, and not a mistake in the question.
question="$(sed -nE "s/^ +(codesign .+) \/usr\/local\/bin\/gather-windows$/\1/p" Installer/Instructions.txt)"
[[ -n "$question" ]] || fail "the instructions do not ask whether the program is this one"
for other in "$program" /bin/ls; do
    status=0
    eval "$question \"\$other\"" 2> /dev/null || status=$?
    [[ $status == 3 ]] || fail "the instructions take $other for the released program, or cannot tell: status $status"
done
# They would tell who built it.
! LC_ALL=C grep -qaF -e "$PWD" -e "$HOME" "$program" || fail "the program contains paths of this Mac"

echo "- Another kind of Mac is refused, by rules that need no script"
rules="$content/Distribution"
# The messages of macOS start with the name of the product. The one for the processor has no reason, so the title has it.
[[ "$(attribute '//title' "$rules")" == "gather-windows for Apple silicon" ]] || fail "the title does not name the processor"
[[ "$(attribute '//options/@hostArchitectures' "$rules")" == arm64 ]] || fail "not only for Apple silicon"
[[ "$(attribute '//volume-check/allowed-os-versions/os-version/@min' "$rules")" == 27.0 &&
    "$(xmllint --xpath 'count(//os-version)' "$rules")" == 1 ]] || fail "not only from macOS 27"

echo "- The only script in the rules asks before another program is replaced, and starts none"
[[ "$(xmllint --xpath 'concat(count(//script), count(//@script), count(//installation-check), count(//@allow-external-scripts))' "$rules")" == 1110 &&
    "$(attribute '//installation-check/@script' "$rules")" == "nothingIsReplaced()" ]] || fail "the rules have another script"
attribute '//script' "$rules" > "$folder/rule.js"
[[ "$(< "$folder/rule.js")" == "$(attribute '//script' Installer/distribution.xml)" ]] || fail "the script of the rules changed"
# With stand-ins for the two objects of Installer. They have nothing but this, so that any other call fails.
cat >> "$folder/rule.js" <<'STAND_IN'
ObjC.import('Foundation')
var root
var manager = $.NSFileManager.defaultManager
var system = { files: {
    fileExistsAtPath: path => manager.fileExistsAtPath(root + path),
    linkExistsAtPath: path => ObjC.unwrap(manager.destinationOfSymbolicLinkAtPathError(root + path, null)) !== undefined
} }
var my = { result: {} }
function run(arguments) {
    root = arguments[0]
    if (arguments[1] == 'without links') { delete system.files.linkExistsAtPath }
    return [nothingIsReplaced(), my.result.type, my.result.title, my.result.message].join('|')
}
STAND_IN
place="$folder/mac/usr/local/bin/gather-windows"
receipt="$folder/mac/var/db/receipts/$id.plist"
mkdir -p "$(dirname "$place")" "$(dirname "$receipt")"
# Usage: rule asks|"asks nothing" WHAT ["without links"]
rule() {
    local answer
    answer="$(osascript -l JavaScript "$folder/rule.js" "$folder/mac" "${3:-}")" || fail "the rule fails with $2"
    if [[ "$1" == asks ]]; then
        [[ "$answer" == "false|Warn|Another program has this name|The file /usr/local/bin/gather-windows "*"will be replaced"* ]]
    else
        [[ "$answer" == "true|||" ]]
    fi || fail "the rule should say \"$1\" with $2: $answer"
}
rule "asks nothing" "nothing there"
touch "$place"
rule asks "another program, or ours without a package"
touch "$receipt"
rule "asks nothing" "a program and a receipt of ours"
rm "$receipt" "$place"
mkdir "$place"
rule asks "a folder"
rmdir "$place"
ln -s /bin/ls "$place"
rule asks "a link"
rm "$place"
ln -s /no/such/program "$place"
rule asks "a link without its target"
rule "asks nothing" "a macOS that cannot look for links" "without links"
touch "$receipt"
rule "asks nothing" "a link and a receipt of ours"
rm "$place"
rule "asks nothing" "only an old receipt"

echo "- The checks of the built program also pass for the one in the package"
mkdir "$folder/programs"
cp "$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)"/{parktest,ospark-check} "$program" "$folder/programs"
for check in gather-options settings log; do "Scripts/check-$check.sh" "$folder/programs" | sed 's/^/  /'; done
