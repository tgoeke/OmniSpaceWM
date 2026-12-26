#!/bin/bash
# Runs inside the virtual Mac of docs/virtual-mac.md, and nowhere else. virtual-mac.sh sends it there and starts it.
# Usage: virtual-mac-guest.sh prepare CHECKSUM DNS ...              puts GitHub's runner, which it reads, and the mark there
#        virtual-mac-guest.sh shutdown
#        virtual-mac-guest.sh closed SECONDS ADDRESS ...            says whether it reaches the internet, and no ADDRESS
#        virtual-mac-guest.sh run REPOSITORY RUN COMMIT BRANCH      reads a registration, and does this one job
set -euo pipefail

fail() {
    echo "FAILED: $1" >&2
    exit 1
}
# On a real Mac nothing below may happen, whatever else is true.
[[ "$(/usr/sbin/sysctl -n kern.hv_vmm_present)" == 1 ]] || fail "This is only for inside the virtual Mac."
mark="/Library/Application Support/works.summitcode.omnispacewm/throwaway-virtual-mac"
runner="$HOME/ospark-runner"

prepare() {
    local checksum="$1" archive="$HOME/runner.tar.gz" macos service services
    shift
    macos="$(sw_vers -productVersion)"
    [[ "${macos%%.*}" == 27 ]] || fail "The image has macOS $macos, and check.yml wants 27."
    [[ -d /Applications/Xcode_27.3.app/Contents/Developer ]] || fail "The image has no /Applications/Xcode_27.3.app: $(ls -d /Applications/Xcode*)"
    sudo -n true || fail "sudo asks for a password, and nobody could answer."
    cat > "$archive"
    echo "$checksum  $archive" | shasum -a 256 -c - || fail "The runner did not arrive as it was sent."
    mkdir "$runner"
    tar xzf "$archive" -C "$runner"
    rm "$archive"
    # As on GitHub's Macs. Without it, a script cannot make macOS trust the root of the test in check.yml.
    sudo -n security authorizationdb write com.apple.trust-settings.admin allow
    # The virtual Mac may not ask the host, which macOS would do by default.
    services="$(networksetup -listallnetworkservices | tail -n +2)"
    while IFS= read -r service; do
        [[ "$service" == \** ]] || sudo -n networksetup -setdnsservers "$service" "$@"
    done <<< "$services"
    sudo -n mkdir -p /usr/local/bin "$(dirname "$mark")"
    # Last, so that an image that is only half prepared has none.
    echo "This Mac is deleted after one job. Scripts/throwaway-mac.sh looks for this file." | sudo -n tee "$mark" > /dev/null
    sync
}

closed() {
    local limit="$1" started=$SECONDS address
    shift
    [[ $# -ge 1 ]] || fail "There is no address to try."
    # Any answer counts. The first seconds go by without a network.
    until curl -s --max-time 10 -o /dev/null https://api.github.com; do
        ((SECONDS - started < limit)) || fail "GitHub cannot be reached from the virtual Mac."
        sleep 1
    done
    # The gateway is the host, under the address that it has in this network.
    for address in "$(route -n get default | awk '$1 == "gateway:" { print $2 }')" "$@"; do
        [[ "$address" =~ ^[0-9.]+$ ]] || fail "An address to try is not one."
        ! ping -c 2 -t 4 "$address" > /dev/null 2>&1 || fail "The virtual Mac reaches the host or the home network."
    done
    echo "- It reaches GitHub, and neither the host nor the router"
}

run() {
    local repository="$1" number="$2" commit="$3" branch="$4" hook="$HOME/job-started.sh"
    [[ "$repository" =~ ^[A-Za-z0-9._/-]+$ && "$number" =~ ^[0-9]+$ && "$commit" =~ ^[0-9a-f]{40}$ && "$branch" =~ ^[a-z]+$ ]] ||
        fail "The job is not described as it should be."
    [[ -f "$mark" ]] || fail "This image was not prepared."
    # The runner starts this before the first step of the job, and does not go on if it fails.
    cat > "$hook" <<HOOK
#!/bin/bash
[[ "\$GITHUB_REPOSITORY \$GITHUB_RUN_ID \$GITHUB_SHA \$GITHUB_EVENT_NAME \$GITHUB_REF" == "$repository $number $commit push refs/heads/$branch" ]] ||
    { echo "::error::This virtual Mac was started for another run, so it does nothing."; exit 1; }
HOOK
    chmod +x "$hook"
    export ACTIONS_RUNNER_HOOK_JOB_STARTED="$hook"
    # The runner takes it from here, and removes it before the job starts. As an argument, every program could read it.
    IFS= read -r ACTIONS_RUNNER_INPUT_JITCONFIG || true
    [[ -n "$ACTIONS_RUNNER_INPUT_JITCONFIG" ]] || fail "No registration arrived."
    export ACTIONS_RUNNER_INPUT_JITCONFIG
    cd "$runner"
    exec ./run.sh < /dev/null
}

command="${1:-}"
[[ "$command" =~ ^(prepare|shutdown|closed|run)$ ]] || fail "Unknown command: $command"
shift
if [[ "$command" == shutdown ]]; then
    sync
    exec sudo -n shutdown -h now
fi
"$command" "$@"
