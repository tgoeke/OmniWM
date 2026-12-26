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

# From here on, Git works only on the copy. The list above still follows the ignored files of the developer.
source Scripts/plain-git.sh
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
    pkgutil --expand-full "$package" "$folder/$1"
}
# Git does not report this file, and with it the build would fail.
echo "Sources/gather-windows/Hidden.swift" >> "$copy/.git/info/exclude"
echo '#error("a file that is not in the commit was built")' > "$copy/Sources/gather-windows/Hidden.swift"
[[ "$(source_version)" == "$version (commit $head)" ]] || fail "Git reports the hidden file"
make_package "$version"
rm "$copy/Sources/gather-windows/Hidden.swift"
Scripts/check-package-contents.sh "$copy/.build/package/gather-windows-$version.pkg" "$version (commit $head)"

echo "- A program that is built without a package names its source too, also after a commit without code"
says() {
    local output
    output="$("$guard" "$1" --version 2>&1)" || fail "--version: status $?"
    [[ "$output" == "gather-windows $2" ]] || fail "--version printed: $output, and not: gather-windows $2"
}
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
[[ "$(xmllint --xpath 'string(//pkg-info/@version)' "$folder/$older/gather-windows.pkg/PackageInfo")" == "$older" ]] ||
    fail "VERSION does not set the version of the package"

echo "The package has what it should, and nothing was installed"
