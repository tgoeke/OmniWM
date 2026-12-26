#!/bin/bash
# Installs an older package, updates it and removes it again. It changes the Mac, so it runs only on GitHub's own
# machines, which are thrown away afterwards.
# Usage: try-package-on-github.sh OLDER.pkg NEWER.pkg
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

# The same rule as in Tests/GitHubRunner.
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] ||
    fail "packages are installed only on GitHub's own machines"

id=omnipark.gather-windows
program=/usr/local/bin/gather-windows
documents=/usr/local/share/doc/gather-windows
settings="$HOME/.config/omnipark"
receipts() { pkgutil --pkgs | grep -i gather-windows || true; }
[[ ! -e "$program" && ! -e "$documents" && ! -e "$settings" && -z "$(receipts)" ]] || fail "this Mac is not clean"

mkdir -p "$settings"
echo '{ "rescue.moving": 5 }' > "$settings/settings.json"
state() { ls -lTRA "$settings"; cat "$settings/settings.json"; }
before="$(state)"
folders="$(stat -f '%Sp %Su %Sg %N' /usr/local /usr/local/bin)"

# Usage: install PACKAGE   Compares what is there afterwards with the package.
install() {
    local version copies
    version="$(basename "$1" .pkg)"
    version="${version#gather-windows-}"
    sudo -n installer -pkg "$1" -target /
    [[ "$("$program" --version)" == "gather-windows $version (commit "* ]] || fail "$("$program" --version) is installed"
    [[ "$(receipts)" == "$id" ]] || fail "other receipts: $(receipts)"
    pkgutil --pkg-info "$id" | grep -qx "version: $version" || fail "the receipt has another version"
    copies="$(sudo -n find /usr/local /opt /Applications "$HOME/.local" -name 'gather-windows*' ! -type d 2> /dev/null || true)"
    [[ "$copies" == "$program" ]] || fail "not one copy: $copies"
    [[ "$(command -v gather-windows)" == "$program" ]] || fail "a terminal does not find it"
    [[ "$(stat -f '%Sp %Su %Sg' "$program")" == "-rwxr-xr-x root wheel" ]] || fail "$(ls -l "$program")"
    [[ "$(ls "$documents" | tr '\n' ' ')" == "Instructions.txt LICENSE " ]] || fail "other documents"
    [[ "$(state)" == "$before" ]] || fail "the settings changed"
}
install "$1"
install "$2"
echo "Folders before:" "$folders"
echo "Folders after:" "$(stat -f '%Sp %Su %Sg %N' /usr/local /usr/local/bin)"

# As the instructions say.
commands="$(sed -nE 's/^ +(sudo .+)$/\1/p' "$documents/Instructions.txt")"
[[ -n "$commands" ]] || fail "the instructions do not say how to remove it"
bash -euo pipefail -c "$commands"
[[ ! -e "$program" && ! -e "$documents" && -z "$(receipts)" ]] || fail "something is left"
[[ "$(state)" == "$before" ]] || fail "removing changed the settings"

echo "The package was installed, updated and removed, and the settings are unchanged"
