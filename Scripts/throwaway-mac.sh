#!/bin/bash
# Says whether this Mac is thrown away after the job: one of GitHub's, or the virtual Mac of docs/virtual-mac.md.
# The steps that install packages or change trust ask it first. Both kinds are virtual machines, and macOS itself says that,
# so a real Mac is never one, whatever its files and variables say. check.yml and Tests/GitHubRunner ask the same.
# Usage: throwaway-mac.sh MACHINE   MACHINE is `runner.environment` of GitHub. Exit status 1 if it is no such Mac.
set -euo pipefail
machine="${1:-}/${GITHUB_ACTIONS:-}/${RUNNER_ENVIRONMENT:-}"
# In the prepared image.
mark="/Library/Application Support/works.summitcode.omnispacewm/throwaway-virtual-mac"
virtual="$(/usr/sbin/sysctl -n kern.hv_vmm_present)" || virtual="no answer"
if [[ "$virtual" == 1 ]]; then
    [[ "$machine" != github-hosted/true/github-hosted ]] || exit 0
    [[ "$machine" != self-hosted/true/self-hosted || ! -f "$mark" ]] || exit 0
fi
echo "This Mac is not thrown away: MACHINE/GITHUB_ACTIONS/RUNNER_ENVIRONMENT is $machine, kern.hv_vmm_present is $virtual, and the mark is $([[ -f "$mark" ]] && echo there || echo missing)." >&2
exit 1
