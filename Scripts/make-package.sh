#!/bin/bash
# Builds the installer package of gather-windows in .build/package, without a signature. It installs nothing.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
source="$(Scripts/source-version.sh)"
if [[ "$source" == *"uncommitted changes)" ]]; then
    echo "No package was made: there are changes that are not committed, so its commit would not say what is in it." >&2
    git status --short >&2
    exit 1
elif [[ "$source" == *"unknown)" ]]; then
    echo "No package was made: this folder is not a Git repository with a commit, so its source is unknown." >&2
    exit 1
fi
version="${source%% *}"

# From a new copy of the commit, because Git does not report every file here that a build would use.
checkout=.build/package-source
rm -rf "$checkout"
# No hook of the developer may change the files.
git -c core.hooksPath=/dev/null clone -q --no-checkout . "$checkout"
git -C "$checkout" -c core.hooksPath=/dev/null checkout -q --detach "$(git rev-parse HEAD)"
build=(xcrun swift build ${flags[@]+"${flags[@]}"} --package-path "$checkout" -c release --product gather-windows)
"${build[@]}"
program="$("${build[@]}" --show-bin-path)/gather-windows"

folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
documents="$folder/root/usr/local/share/doc/gather-windows"
mkdir -p "$folder/root/usr/local/bin" "$documents"
cp "$program" "$folder/root/usr/local/bin/"
cp "$checkout/LICENSE" "$checkout/Installer/Instructions.txt" "$documents/"
installed="$folder/root/usr/local/bin/gather-windows"
# The names for a debugger contain the folder of the build. Removing them breaks the signature that makes
# macOS start the program, so it gets the same kind again, without a certificate. With the limits of the hardened
# runtime, which a signed release has too, so that they are tested.
strip -S "$installed"
codesign --force --sign - --options runtime --identifier com.summitcodeworks.omnispacewm.gather-windows "$installed"
[[ "$(lipo -archs "$installed")" == arm64 ]] || { echo "No package was made: the program is for $(lipo -archs "$installed")." >&2; exit 1; }
# Whatever the settings of the shell are.
chmod -R u=rwX,go=rX "$folder/root"

# The commit could have changed since the check.
says="$(Scripts/without-windows.sh "$installed" --version)"
if [[ "$says" != "gather-windows $source" ]]; then
    echo "No package was made: the program says \"$says\", and not \"gather-windows $source\"." >&2
    exit 1
fi

package="gather-windows-$version.pkg"
pkgbuild --root "$folder/root" --install-location / --ownership recommended \
    --identifier com.summitcodeworks.omnispacewm.gather-windows --version "$version" "$folder/all.pkg"
# macOS can mark every new file with com.apple.provenance, which cannot be removed, and pkgbuild adds a "._" file
# for each mark. So the package gets its list and its files again without them.
pkgutil --expand "$folder/all.pkg" "$folder/parts"
lsbom "$folder/parts/Bom" | grep -v '/\._' > "$folder/list"
rm "$folder/parts/Bom"
mkbom -i "$folder/list" "$folder/parts/Bom"
(cd "$folder/root" && find . | sort | cpio -o --quiet --format odc -R 0:0 | gzip -9n) > "$folder/parts/Payload"
# Installing must not change the owner or mode of folders that exist, such as /usr/local/bin.
sed -i '' -E "s/overwrite-permissions=\"true\"/overwrite-permissions=\"false\"/
    s/numberOfFiles=\"[0-9]+\"/numberOfFiles=\"$(($(wc -l < "$folder/list")))\"/" "$folder/parts/PackageInfo"
pkgutil --flatten "$folder/parts" "$folder/gather-windows.pkg"
productbuild --distribution "$checkout/Installer/distribution.xml" --package-path "$folder" "$folder/$package"
mkdir -p .build/package
mv -f "$folder/$package" .build/package/
echo "Made .build/package/$package from commit ${source#*commit }" | tr -d ')'
