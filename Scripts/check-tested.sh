#!/bin/bash
# Stops unless the newest check of this commit on the branch ospark passed (check.yml). It only reads.
# Usage: check-tested.sh COMMIT   With GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
commit="$1"

fail() {
    echo "${GITHUB_ACTIONS:+::error::}$1"
    exit 1
}

[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || fail "A commit has 40 characters, not: $commit"
file=.github/workflows/check.yml
# Everything is compared here again, so that a wrong answer to the question does not count.
# GitHub can add @ and the branch to the path of the workflow.
found="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/${file##*/}/runs?head_sha=$commit&event=push&branch=ospark&per_page=100" \
    --jq "[.workflow_runs[] | select(.head_sha == \"$commit\" and .event == \"push\" and .head_branch == \"ospark\" and
        (.path // \"\" | split(\"@\")[0]) == \"$file\" and .head_repository.full_name == \"$GITHUB_REPOSITORY\")] |
        max_by([.run_started_at, .id]) | if . == null then \"none\" else \"\\(.status) \\(.conclusion) \\(.id)\" end")" ||
    fail "GitHub did not say whether the check of commit ${commit:0:9} passed."
case "$found" in
    "completed success "*) echo "The check of commit ${commit:0:9} passed: run ${found##* }" ;;
    none) fail "Commit ${commit:0:9} was never checked on the branch ospark. Push it there, and wait until its check is green." ;;
    completed\ *) fail "The check of commit ${commit:0:9} did not pass: run ${found##* }." ;;
    *) fail "The check of commit ${commit:0:9} has not ended. Wait until it is green, then start again." ;;
esac
