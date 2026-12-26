#!/bin/bash
# Says whether a signed package is the tested one plus signatures: the same files, rules, owners, permissions and code.
# Usage: compare-packages.sh TESTED SIGNED VERSION COMMIT
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT

fail() {
    echo "::error::After signing: $1"
    exit 1
}

for which in tested signed; do
    package="$1"
    [[ $which == tested ]] || package="$2"
    pkgutil --expand "$package" "$folder/$which"
    parts="$folder/$which/gather-windows.pkg"
    mkdir "$folder/$which-files"
    (cd "$folder/$which" && find . | sort) > "$folder/$which-parts"
    # The list and the files are written separately. Sizes and checksums are compared with the files below.
    lsbom -p Mugf "$parts/Bom" > "$folder/$which-list"
    gunzip -c "$parts/Payload" | cpio -itvn --quiet | awk '{ print $1, $3, $4, $NF }' > "$folder/$which-payload"
    (cd "$folder/$which-files" && gunzip -c "$parts/Payload" | cpio -idm --quiet)
done
for same in parts list payload; do
    diff "$folder/tested-$same" "$folder/signed-$same" || fail "the $same of the package changed."
done
for same in Distribution gather-windows.pkg/PackageInfo; do
    cmp "$folder/tested/$same" "$folder/signed/$same" || fail "$same changed."
done
lsbom -f -p fsc "$folder/signed/gather-windows.pkg/Bom" | while IFS=$'\t' read -r file size sum; do
    [[ "$(cksum < "$folder/signed-files/$file")" == "$sum $size" ]] || fail "the size or checksum of $file is wrong."
done

path=usr/local/bin/gather-windows
diff -r -x gather-windows "$folder/tested-files/usr/local/bin" "$folder/signed-files/usr/local/bin" || fail "a program was added."
diff -r "$folder/tested-files/usr/local/share" "$folder/signed-files/usr/local/share" || fail "a document changed."
signed="$folder/signed-files/$path"
description="$(codesign -dv "$signed" 2>&1)"
[[ "$description" == *"Identifier=omnipark.gather-windows"$'\n'* ]] || fail "the program has another identifier."
[[ "$description" =~ flags=0x[0-9a-f]+\(runtime\) ]] || fail "the program is not limited by the hardened runtime, or has no certificate."
[[ -z "$(codesign -d --entitlements - --xml "$signed" 2> /dev/null)" ]] || fail "the program got special rights."
says="$("$scripts/without-windows.sh" "$signed" --version)"
[[ "$says" == "gather-windows $3 (commit ${4:0:9})" ]] || fail "the program says $says."

# Without the signatures, the code is the same, byte for byte. Only one number in the header may differ: the
# memory for the last part of the file, which holds the signature. It keeps its size when the signature is removed.
for which in tested signed; do
    cp "$folder/$which-files/$path" "$folder/$which-code"
    codesign --remove-signature "$folder/$which-code"
    otool -l "$folder/$which-code" | sed 1d > "$folder/$which-header"
done
bytes="$(cmp -l "$folder/tested-code" "$folder/signed-code" || true)"
[[ "$(stat -f %z "$folder/tested-code")" == "$(stat -f %z "$folder/signed-code")" ]] || fail "the code has another size."
if [[ -n "$bytes" ]]; then
    [[ "$(diff "$folder/tested-header" "$folder/signed-header" | grep -c '^[<>]')" == 2 &&
        "$(diff "$folder/tested-header" "$folder/signed-header" | grep -c '^[<>] *vmsize 0x')" == 2 &&
        "$(awk '{ print int(($1 - 1) / 8) }' <<< "$bytes" | sort -u | wc -l)" -eq 1 ]] || fail "the code changed."
fi
echo "The signed package is the tested one, with signatures"
