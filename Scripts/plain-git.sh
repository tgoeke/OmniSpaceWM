# For `source` in a release, and in a test that makes throwaway Git repositories. Git then ignores the settings of the
# developer, which could sign with a key, open a dialog or an editor, or run a hook, and the attributes, which could change
# the files of a commit.
unset "${!GIT_CONFIG@}" GIT_TEMPLATE_DIR GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_ASKPASS SSH_ASKPASS
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_TERMINAL_PROMPT=0 GIT_EDITOR=false
export GIT_ATTR_NOSYSTEM=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.attributesFile GIT_CONFIG_VALUE_0=/dev/null
