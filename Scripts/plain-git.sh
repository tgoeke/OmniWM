# For `source` in a test that makes throwaway Git repositories. Git then ignores the settings of the developer, which
# could sign with a key, open a dialog or an editor, or run a hook.
unset "${!GIT_CONFIG@}" GIT_TEMPLATE_DIR GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_ASKPASS SSH_ASKPASS
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_TERMINAL_PROMPT=0 GIT_EDITOR=false
