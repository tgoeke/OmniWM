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
# memory of __LINKEDIT, the last part of the file, which holds the signature. It stays larger when the signature
# is removed. So this checks that number, and sets it to 0 in both.
for which in tested signed; do
    cp "$folder/$which-files/$path" "$folder/$which-code"
    codesign --remove-signature "$folder/$which-code"
    perl -e '
        open(my $file, "+<:raw", $ARGV[0]) or die "it cannot be opened\n";
        read($file, my $header, 32) == 32 or die "it is too short\n";
        my ($magic, $commands) = (unpack("V8", $header))[0, 4];
        $magic == 0xfeedfacf or die "it is not a program for one 64-bit processor\n";
        my ($place, $found) = (32, 0);
        for (1 .. $commands) {
            seek($file, $place, 0);
            read($file, my $command, 56) >= 8 or die "its header is damaged\n";
            my ($kind, $size) = unpack("V2", $command);
            if ($kind == 0x19 && unpack("x8 Z16", $command) eq "__LINKEDIT") {
                my ($memory, $bytes) = (unpack("x24 Q<4", $command))[1, 3];
                $found++;
                # Whole pages of 16 KB, enough for the content, and at most 64 KB more for a signature.
                $memory % 0x4000 == 0 && $memory >= $bytes && $memory - $bytes < 0x14000 or die "the size of __LINKEDIT is wrong\n";
                seek($file, $place + 32, 0);
                print $file "\0" x 8;
            }
            $place += $size;
        }
        $found == 1 or die "it does not have one __LINKEDIT\n";
        close($file) or die "it cannot be written\n";
    ' "$folder/$which-code" || fail "the header of the $which program cannot be compared."
done
cmp "$folder/tested-code" "$folder/signed-code" || fail "the code changed."
echo "The signed package is the tested one, with signatures"
