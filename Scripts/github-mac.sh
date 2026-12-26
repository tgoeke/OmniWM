# For check-signing.sh and sign-package.sh, which change the list of keychains only on a machine that GitHub throws away.
# Usage: source Scripts/github-mac.sh

# A variable alone could also be set on the Mac of a person. The account of GitHub's Macs has this name.
is_github_mac() {
    [[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted && "$(id -un)" == runner ]]
}

# Usage: read_keychains FILE   Sets `keychains` to the user's list. FILE is for the answer of macOS. Without a list that is
# complete it fails, so that nothing replaces a list that could not be read. The caller has `limited`.
read_keychains() {
    local line pattern='^ *"(/.+)"$'
    keychains=()
    limited security list-keychains -d user < /dev/null > "$1" || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ $pattern ]] || return 1
        keychains+=("${BASH_REMATCH[1]}")
    done < "$1"
    [[ ${#keychains[@]} -gt 0 ]]
}
