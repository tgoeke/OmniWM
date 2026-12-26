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
    pkgutil --payload-files "$package" | sort > "$folder/$1-files"
    pkgutil --expand-full "$package" "$folder/$1"
}
make_package "$version"
content="$folder/$version"
info="$content/gather-windows.pkg/PackageInfo"
attribute() { xmllint --xpath "string($1)" "$2"; }

echo "- Only the program, the license and the instructions, and no script"
diff - "$folder/$version-files" <<'FILES' || fail "the package has other contents"
.
./usr
./usr/local
./usr/local/bin
./usr/local/bin/gather-windows
./usr/local/share
./usr/local/share/doc
./usr/local/share/doc/gather-windows
./usr/local/share/doc/gather-windows/Instructions.txt
./usr/local/share/doc/gather-windows/LICENSE
FILES
[[ "$(cd "$content" && find . -type f ! -path './gather-windows.pkg/Payload/*' | sort | tr '\n' ' ')" == \
    "./Distribution ./gather-windows.pkg/Bom ./gather-windows.pkg/PackageInfo " ]] || fail "the package has other parts"
[[ "$(xmllint --xpath 'count(//scripts)' "$info")" == 0 ]] || fail "the package runs a script"
documents="$content/gather-windows.pkg/Payload/usr/local/share/doc/gather-windows"
cmp LICENSE "$documents/LICENSE" || fail "another license"
cmp Installer/Instructions.txt "$documents/Instructions.txt" || fail "other instructions"

echo "- Files that belong to root, in a fixed place"
lsbom -s "$content/gather-windows.pkg/Bom" | sort | diff "$folder/$version-files" - || fail "macOS gets another list"
wrong="$(lsbom -p MUGf "$content/gather-windows.pkg/Bom" |
    grep -vE '^(drwxr-xr-x|-rwxr-xr-x|-rw-r--r--)[[:space:]]+root[[:space:]]+wheel[[:space:]]+\.' || true)"
[[ -z "$wrong" ]] || fail "other owners or modes: $wrong"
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

echo "- Another kind of Mac is refused with a reason"
rules="$content/Distribution"
[[ "$(attribute '//options/@hostArchitectures' "$rules")" == arm64 ]] || fail "not only for Apple silicon"
[[ "$(attribute '//volume-check/allowed-os-versions/os-version/@min' "$rules")" == 27.0 ]] || fail "not only from macOS 27"
{
    echo "const apple = '$(attribute '//installation-check/@script' "$rules")';"
    cat <<'STANDINS'
function judge(chip, version) {
    const parts = text => text.split('.').map(Number);
    const system = {
        sysctl: name => name === 'hw.optional.arm64' ? chip : undefined,
        version: { ProductVersion: version },
        compareVersions: (a, b) => {
            const [x, y] = [parts(a), parts(b)];
            for (let i = 0; i < Math.max(x.length, y.length); i++) {
                const d = (x[i] || 0) - (y[i] || 0);
                if (d) return Math.sign(d);
            }
            return 0;
        },
    };
    const my = { result: {} };
    const answer = new Function('system', 'my', rules + '\nreturn ' + apple)(system, my);
    return `${chip} ${version}: ${answer} ${my.result.type || ''} ${my.result.message || ''}`.trim();
}
STANDINS
    # As a JavaScript text, whatever is in it.
    printf 'const rules = decodeURIComponent("'
    attribute '//installer-gui-script/script' "$rules" | xxd -p | tr -d '\n' | sed 's/../%&/g'
    echo '");'
    echo "[[1,'27.0'],['1','27.3.1'],[1,'28.0'],[1,'26.9'],[1,'9.0'],[0,'27.0'],[undefined,'27.0'],[null,'26.0']]"
    echo "    .map(mac => judge(...mac)).join('\n')"
} > "$folder/rules.js"
answers="$(osascript -l JavaScript "$folder/rules.js")"
chip="false Fatal gather-windows needs a Mac with Apple silicon. This Mac has an Intel processor."
old() { echo "false Fatal gather-windows needs macOS 27 or later. This Mac has macOS $1."; }
diff - <(echo "$answers") <<ANSWERS || fail "the rules judge a Mac wrongly"
1 27.0: true
1 27.3.1: true
1 28.0: true
1 26.9: $(old 26.9)
1 9.0: $(old 9.0)
0 27.0: $chip
undefined 27.0: $chip
null 26.0: $chip
ANSWERS

echo "- The checks of the built program also pass for the one in the package"
mkdir "$folder/programs"
cp "$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)"/{parktest,omnipark-check} "$program" "$folder/programs"
for check in gather-options settings log; do "Scripts/check-$check.sh" "$folder/programs" | sed 's/^/  /'; done

echo "- A program that is built without a package names its source too"
echo "changed" >> "$copy/README.md"
xcrun swift build ${flags[@]+"${flags[@]}"} --package-path "$copy" -c release --product gather-windows > "$folder/output" 2>&1 ||
    { cat "$folder/output" >&2; fail "the build of the copy"; }
says "$copy/.build/release/gather-windows" "$version (commit $head, with uncommitted changes)"
git -C "$copy" reset -q --hard

echo "- An older version, for the test of an update on GitHub"
older=0.0.1
echo "$older" > "$copy/VERSION"
commit "An older version"
head="$(git -C "$copy" rev-parse HEAD)"
make_package "$older"
says "$folder/$older/gather-windows.pkg/Payload/usr/local/bin/gather-windows" "$older (commit ${head:0:9})"
[[ "$(attribute '//pkg-info/@version' "$folder/$older/gather-windows.pkg/PackageInfo")" == "$older" ]] ||
    fail "VERSION does not set the version of the package"

echo "- Installing is refused outside GitHub"
mkdir "$folder/stand-ins"
printf '#!/bin/bash\ntouch "%s/used"\nexit 1\n' "$folder" | tee "$folder/stand-ins/sudo" > "$folder/stand-ins/installer"
chmod +x "$folder/stand-ins/"*
for runner in "" "CI=true" "GITHUB_ACTIONS=true" "RUNNER_ENVIRONMENT=github-hosted" \
    "GITHUB_ACTIONS=true RUNNER_ENVIRONMENT=self-hosted"; do
    read -r -a values <<< "$runner"
    output="$(env -u CI -u GITHUB_ACTIONS -u RUNNER_ENVIRONMENT ${values[@]+"${values[@]}"} PATH="$folder/stand-ins:$PATH" \
        HOME="$folder/stand-ins" Scripts/try-package-on-github.sh \
        "$copy/.build/package/gather-windows-"{"$older","$version"}.pkg 2>&1)" && fail "installing with: $runner"
    [[ "$output" == *"only on GitHub's own machines"* && ! -e "$folder/used" ]] || fail "installing with $runner: $output"
done

echo "The package has what it should, and nothing was installed"
