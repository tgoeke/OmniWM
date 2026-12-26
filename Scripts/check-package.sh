#!/bin/bash
# Builds two versions of the package from a copy of this folder in .build/package-check, and checks them without
# installing anything. The copy has its own Git repository, so your changes need not be committed for this.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
copy="$PWD/.build/package-check"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
guard="$PWD/Scripts/without-windows.sh"
id=omnipark.gather-windows

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

commit() {
    git -C "$copy" add -A
    git -C "$copy" -c user.name=check -c user.email=check@example.invalid -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null commit -q -m "$1"
}

# The build of the last time stays, which saves time.
mkdir -p "$copy"
find "$copy" -mindepth 1 -maxdepth 1 ! -name .build -exec rm -rf {} +
rm -rf "$copy/.build/package"
git ls-files -co --exclude-standard | while IFS= read -r file; do
    [[ ! -e "$file" ]] || echo "$file"
done > "$folder/files"
tar -cf - -T "$folder/files" | tar -xpf - -C "$copy"

source_version() { "$copy/Scripts/source-version.sh"; }
version="$(< VERSION)"
[[ "$(source_version)" == "$version (commit unknown)" ]] || fail "a copy without Git: $(source_version)"
git -C "$copy" init -q
commit "The version to check"
head="$(git -C "$copy" rev-parse HEAD)"
head="${head:0:9}"
[[ "$(source_version)" == "$version (commit $head)" ]] || fail "a clean copy: $(source_version)"

# Usage: refuses WHAT   Runs `make package` in the copy.
refuses() {
    local output status=0
    [[ "$(source_version)" == "$version (commit $head, with uncommitted changes)" ]] || fail "$1: $(source_version)"
    output="$(make -C "$copy" package 2>&1)" || status=$?
    [[ $status -ne 0 && "$output" == *"changes that are not committed"*"$2"* ]] || fail "$1: status $status, $output"
    [[ ! -e "$copy/.build/package" ]] || fail "$1: a package was made"
}
echo "stray" > "$copy/stray.txt"
refuses "a new file" stray.txt
rm "$copy/stray.txt"
echo "changed" >> "$copy/README.md"
refuses "a changed file" README.md
git -C "$copy" add README.md
refuses "a changed file that was added" README.md
git -C "$copy" reset -q --hard

# Usage: make_package VERSION   Unpacks it in $folder/VERSION.
make_package() {
    local package="$copy/.build/package/gather-windows-$1.pkg"
    make -C "$copy" package > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "make package"; }
    [[ -e "$package" ]] || fail "$package is missing"
    [[ -z "$(git -C "$copy" status --porcelain)" ]] || fail "Git does not ignore the package"
    pkgutil --expand "$package" "$folder/$1-parts"
    pkgutil --expand-full "$package" "$folder/$1"
}
# Git does not report this file, and with it the build would fail.
echo "Sources/gather-windows/Hidden.swift" >> "$copy/.git/info/exclude"
echo '#error("a file that is not in the commit was built")' > "$copy/Sources/gather-windows/Hidden.swift"
[[ "$(source_version)" == "$version (commit $head)" ]] || fail "Git reports the hidden file"
make_package "$version"
rm "$copy/Sources/gather-windows/Hidden.swift"
content="$folder/$version"
info="$content/gather-windows.pkg/PackageInfo"
attribute() { xmllint --xpath "string($1)" "$2"; }

echo "- Only the program, the license and the instructions, all of them of root, and no script"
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
parts="$folder/$version-parts/gather-windows.pkg"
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
says "$program" "$version (commit $head)"
[[ "$(lipo -archs "$program")" == arm64 ]] || fail "the program is for $(lipo -archs "$program")"
codesign --verify --strict "$program" || fail "macOS would not start the program"
# They would tell who built it.
! LC_ALL=C grep -qaF -e "$PWD" -e "$HOME" "$program" || fail "the program contains paths of this Mac"

echo "- Another kind of Mac is refused, by rules without a script"
rules="$content/Distribution"
# The messages of macOS start with the name of the product. The one for the processor has no reason, so the title has it.
[[ "$(attribute '//title' "$rules")" == "gather-windows for Apple silicon" ]] || fail "the title does not name the processor"
[[ "$(attribute '//options/@hostArchitectures' "$rules")" == arm64 ]] || fail "not only for Apple silicon"
[[ "$(attribute '//volume-check/allowed-os-versions/os-version/@min' "$rules")" == 27.0 &&
    "$(xmllint --xpath 'count(//os-version)' "$rules")" == 1 ]] || fail "not only from macOS 27"
[[ "$(attribute '//options/@require-scripts' "$rules")" == false &&
    "$(xmllint --xpath 'count(//script | //@script | //installation-check)' "$rules")" == 0 ]] || fail "the rules have a script"

echo "- The checks of the built program also pass for the one in the package"
mkdir "$folder/programs"
cp "$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)"/{parktest,omnipark-check} "$program" "$folder/programs"
for check in gather-options settings log; do "Scripts/check-$check.sh" "$folder/programs" | sed 's/^/  /'; done

echo "- A program that is built without a package names its source too, also after a commit without code"
build_copy() {
    xcrun swift build ${flags[@]+"${flags[@]}"} --package-path "$copy" -c release --product gather-windows \
        > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "the build of the copy"; }
}
echo "changed" >> "$copy/README.md"
build_copy
says "$copy/.build/release/gather-windows" "$version (commit $head, with uncommitted changes)"
commit "A change of the README"
head="$(git -C "$copy" rev-parse HEAD)"
head="${head:0:9}"
build_copy
says "$copy/.build/release/gather-windows" "$version (commit $head)"

echo "- An older version, for the test of an update on GitHub"
older=0.0.1
echo "$older" > "$copy/VERSION"
commit "An older version"
head="$(git -C "$copy" rev-parse HEAD)"
make_package "$older"
says "$folder/$older/gather-windows.pkg/Payload/usr/local/bin/gather-windows" "$older (commit ${head:0:9})"
[[ "$(attribute '//pkg-info/@version' "$folder/$older/gather-windows.pkg/PackageInfo")" == "$older" ]] ||
    fail "VERSION does not set the version of the package"

echo "The package has what it should, and nothing was installed"
