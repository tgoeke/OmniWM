# For `source` in check-signing.sh and sign-package.sh, which have `limited`.
# Usage: read_keychains FILE   Sets `keychains` to the user's list. FILE is for the answer of macOS. It fails without a list
# that is complete, so that nothing replaces a list that could not be read, and `problem` says why.
read_keychains() {
    local line pattern='^ *"(/.+)"$'
    keychains=()
    problem="The list of keychains could not be read, so nothing was changed."
    limited security list-keychains -d user < /dev/null > "$1" || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ $pattern ]] || return 1
        keychains+=("${BASH_REMATCH[1]}")
    done < "$1"
    problem="The user's list of keychains is empty, so nothing was changed."
    [[ ${#keychains[@]} -gt 0 ]]
}
