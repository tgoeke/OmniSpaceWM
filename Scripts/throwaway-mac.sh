#!/bin/bash
# Says whether this Mac is thrown away after the job: one of GitHub's, or the virtual Mac of docs/virtual-mac.md.
# The steps that install packages or change trust ask it first. A real Mac is never one, whatever its files and variables say.
# Usage: throwaway-mac.sh MACHINE   MACHINE is `runner.environment` of GitHub. Exit status 1 if it is no such Mac.
set -euo pipefail
machine="${1:-}/${GITHUB_ACTIONS:-}/${RUNNER_ENVIRONMENT:-}"
[[ "$machine" != github-hosted/true/github-hosted ]] || exit 0
# The mark is in the prepared image. macOS itself says whether it runs in a virtual machine. check.yml and
# Tests/GitHubRunner ask the same.
mark="/Library/Application Support/works.summitcode.omnispacewm/throwaway-virtual-mac"
[[ "$machine" == self-hosted/true/self-hosted && "$(/usr/sbin/sysctl -n kern.hv_vmm_present)" == 1 && -f "$mark" ]]
