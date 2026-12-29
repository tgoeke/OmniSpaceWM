#!/bin/bash
# Runs inside the virtual Mac of docs/virtual-mac.md, and nowhere else. virtual-mac.sh sends it there and starts it.
# Usage: virtual-mac-guest.sh take                                  adds what it reads to the archive of GitHub's runner
#        virtual-mac-guest.sh prepare CHECKSUM DNS ...              unpacks that archive, and puts the mark there
#        virtual-mac-guest.sh prepare-app REPOSITORY COMMIT LIX CHECKSUM CHECKSUM-OF-ITS-INSTALLER SOUND CHECKSUM LIMIT PAUSE
#            installs what this commit of the app needs: Nix, its Swift, the tools of `make setup`, and a sound output. LIMIT is
#            for macOS to use that, and PAUSE between two questions, in seconds.
#        virtual-mac-guest.sh shutdown
#        virtual-mac-guest.sh closed LIMIT WEB PROBE PAUSE PORTS PUBLIC ADDRESS ...
#            says whether it reaches the internet, and gets no answer from any ADDRESS. LIMIT is for the internet to
#            answer, WEB for one question to it, PROBE for each try, and PAUSE between two questions, in seconds.
#            PORTS is like "22 80". PUBLIC must answer a ping.
#        virtual-mac-guest.sh run REPOSITORY RUN ATTEMPT JOB COMMIT BRANCH PAUSE
#            reads a registration, and does this one job
set -euo pipefail

fail() {
    echo "FAILED: $1" >&2
    exit 1
}
# On a real Mac nothing below may happen, whatever else is true.
[[ "$(/usr/sbin/sysctl -n kern.hv_vmm_present)" == 1 ]] || fail "This is only for inside the virtual Mac."
# Tart starts this without the folders of ping, route and shutdown.
export PATH="$PATH:/usr/sbin:/sbin"
mark="/Library/Application Support/works.summitcode.omnispacewm/throwaway-virtual-mac"
runner="$HOME/ospark-runner"
archive="$HOME/ospark-runner.tar.gz"

take() { cat >> "$archive"; }

prepare() {
    local checksum="$1" macos service services
    shift
    macos="$(sw_vers -productVersion)"
    [[ "${macos%%.*}" == 27 ]] || fail "The image has macOS $macos, and check.yml wants 27."
    [[ -d /Applications/Xcode_27.3.app/Contents/Developer ]] || fail "The image has no /Applications/Xcode_27.3.app: $(ls -d /Applications/Xcode*)"
    sudo -n true || fail "sudo asks for a password, and nobody could answer."
    echo "$checksum  $archive" | shasum -a 256 -c - || fail "The runner did not arrive as it was sent."
    mkdir "$runner"
    tar xzf "$archive" -C "$runner"
    rm "$archive"
    # The makers of the image turned Gatekeeper off, and GitHub does not.
    sudo -n spctl --global-enable
    [[ "$(spctl --status 2>&1)" == "assessments enabled" ]] || fail "Gatekeeper could not be turned on."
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

# Usage: download ADDRESS CHECKSUM FILE
download() {
    curl -fsSL -o "$3" "$1" || fail "This could not be downloaded: $1"
    echo "$2  $3" | shasum -a 256 -c - > /dev/null || fail "This has another checksum, so it is not used: $1"
}

prepare-app() {
    local repository="$1" commit="$2" lix="$3" lix_checksum="$4" installer_checksum="$5" sound="$6" sound_checksum="$7" limit="$8" pause="$9"
    # It stays, because Nix keeps only what a folder still points to.
    local source="$HOME/omnispacewm-tools" started
    [[ -f "$mark" ]] || fail "This image was not prepared."
    [[ ! -e "$source" ]] || fail "The tools of the app are there already."
    export DEVELOPER_DIR=/Applications/Xcode_27.3.app/Contents/Developer
    # Not local, because the trap can come after the end of this.
    work="$(mktemp -d)"
    trap 'rm -rf "${work:?}"' EXIT

    echo "- The source of the app"
    git init --quiet "$source"
    git -C "$source" fetch --quiet --depth 1 "https://github.com/$repository.git" "$commit" || fail "The source of the app could not be downloaded."
    git -C "$source" checkout --quiet --detach FETCH_HEAD
    [[ "$(git -C "$source" rev-parse HEAD)" == "$commit" ]] || fail "GitHub sent another commit of the app."

    echo "- Nix, as Lix $lix"
    download https://install.lix.systems/lix/lix-installer-aarch64-darwin "$installer_checksum" "$work/lix-installer"
    download "https://releases.lix.systems/lix/lix-$lix/lix-$lix-aarch64-darwin.tar.xz" "$lix_checksum" "$work/lix.tar.xz"
    chmod +x "$work/lix-installer"
    "$work/lix-installer" install macos --no-confirm --nix-package-url "file://$work/lix.tar.xz" \
        --extra-conf "experimental-features = nix-command flakes" || fail "Nix could not be installed."
    export PATH="$PATH:/nix/var/nix/profiles/default/bin"

    echo "- A sound output, BlackHole $sound"
    download "https://existential.audio/downloads/BlackHole2ch-$sound.pkg" "$sound_checksum" "$work/sound.pkg"
    sudo -n installer -pkg "$work/sound.pkg" -target /
    sudo -n killall coreaudiod
    started=$SECONDS
    until [[ "$(system_profiler SPAudioDataType)" == *"Default Output Device: Yes"* ]]; do
        ((SECONDS - started < limit)) || fail "macOS does not use the sound output."
        sleep "$pause"
    done

    cd "$source"
    echo "- Swift, as .swift-version says"
    ./Scripts/swift-toolchain.sh || fail "Swift could not be installed."
    echo "- The tools of the app"
    make setup || fail "The tools of the app could not be installed."
    # Into the cache of this account, where the check finds them again.
    "$HOME/.swiftly/bin/swift" package resolve || fail "The packages of the app could not be downloaded."
    sync
}

# Usage: silent ADDRESS   Stops if it answers, and also if a try itself does not work, because that would prove nothing.
silent() {
    local port said status=0
    [[ "$1" =~ ^[0-9.]+$ ]] || fail "An address to try is not one."
    # 0 is an answer. 2 means that the ping was sent, and nothing came back.
    LC_ALL=C ping -c 2 -t "$probe" "$1" > /dev/null 2>&1 || status=$?
    [[ $status != 0 ]] || fail "The virtual Mac reaches the host or the home network: something answers a ping."
    [[ $status == 2 ]] || fail "The ping to the host or the home network did not work, so nothing is proven: $status."
    for port in $ports; do
        # A refusal is an answer too.
        ! said="$(LC_ALL=C nc -v -n -z -G "$probe" "$1" "$port" 2>&1)" || said="Connection accepted"
        case "$said" in
            *"Connection accepted" | *"Connection refused") fail "The virtual Mac reaches the host or the home network: something answers at port $port." ;;
            *"Operation timed out") ;;
            *) fail "The try at port $port did not work, so nothing is proven: ${said##*: }" ;;
        esac
    done
}

closed() {
    local limit="$1" web="$2" probe="$3" pause="$4" ports="$5" public="$6" started=$SECONDS address interface own others status=0
    shift 6
    [[ $# -ge 1 && -n "$ports" ]] || fail "There is no address or port to try."
    # Any answer counts. The first seconds go by without a network.
    until curl -s --max-time "$web" -o /dev/null https://api.github.com; do
        ((SECONDS - started < limit)) || fail "GitHub cannot be reached from the virtual Mac."
        sleep "$pause"
    done
    # Silence only counts if the same question gets an answer elsewhere.
    LC_ALL=C ping -c 2 -t "$probe" "$public" > /dev/null 2>&1 || fail "A ping to the internet gets no answer, so silence at home would prove nothing."
    LC_ALL=C nc -z -G "$probe" api.github.com 443 > /dev/null 2>&1 || fail "nc does not reach the internet, so silence at home would prove nothing."
    # The gateway is the host, under the address that it has in this network.
    for address in "$(route -n get default | awk '$1 == "gateway:" { print $2 }')" "$@"; do silent "$address"; done
    # With IPv6, every device in the same network answers to one address, and the virtual Mac answers itself, which shows
    # that the try works.
    interface="$(route -n get default | awk '$1 == "interface:" { print $2 }')"
    own="$(ifconfig "$interface")" || fail "The network of the virtual Mac could not be read, so nothing is proven."
    own="$(awk '$1 == "inet6" { print $2 }' <<< "$own")"
    if [[ -n "$own" ]]; then
        # It has no limit of its own.
        others="$(LC_ALL=C perl -e 'alarm shift; exec @ARGV' "$probe" ping6 -n -c 2 "ff02::1%$interface" 2> /dev/null)" || status=$?
        [[ $status == 0 ]] || fail "The ping with IPv6 did not work, so nothing is proven: $status."
        others="$(sed -nE 's/^[0-9]+ bytes from ([^ ,]+).*/\1/p' <<< "$others")"
        grep -qxF "$own" <<< "$others" || fail "The virtual Mac does not even answer itself with IPv6, so nothing is proven."
        [[ -z "$(grep -vxF "$own" <<< "$others" || true)" ]] || fail "The virtual Mac reaches the host or the home network with IPv6."
    fi
    echo "- It reaches GitHub. The host and the router do not answer, and nothing does with IPv6"
}

run() {
    local repository="$1" number="$2" attempt="$3" job="$4" commit="$5" branch="$6" pause="$7" status=0
    local hook="$HOME/job-started.sh" other="$HOME/other-job"
    [[ "$repository" =~ ^[A-Za-z0-9._/-]+$ && "$number/$attempt/$pause" =~ ^[0-9]+/[0-9]+/[0-9]+$ && "$job" =~ ^[a-z]+$ && "$branch" =~ ^[A-Za-z0-9_+=,@][A-Za-z0-9._/+=,@-]*$ && "$commit" =~ ^[0-9a-f]{40}$ ]] ||
        fail "The job is not described as it should be."
    [[ -f "$mark" ]] || fail "This image was not prepared."
    # The runner starts this before the first step. A failure alone would not be enough, because the runner still does the
    # steps with `if: always()`. So for another job, this ends the part of the runner that does the steps, then the machine,
    # and never returns. Without that part among the programs that started it, it ends none of them, because one in between
    # could be what the runner waits for. Nothing reads its output then, so there is none.
    cat > "$hook" <<HOOK
#!/bin/bash
set +eu
[[ "\$GITHUB_REPOSITORY \$GITHUB_RUN_ID \$GITHUB_RUN_ATTEMPT \$GITHUB_JOB \$GITHUB_SHA \$GITHUB_EVENT_NAME \$GITHUB_REF" != "$repository $number $attempt $job $commit push refs/heads/$branch" ]] || exit 0
trap '' INT TERM HUP
touch "$other"
exec > /dev/null 2>&1 < /dev/null
program="\$PPID"
while [[ "\$program" =~ ^[0-9]+$ && "\$program" -gt 1 ]]; do
    name="\$(/bin/ps -ww -o comm= -p "\$program")"
    if [[ "\${name##*/}" == Runner.Worker ]]; then
        kill -9 "\$program"
        break
    fi
    program="\$(/bin/ps -o ppid= -p "\$program" | tr -d ' ')"
done
while :; do
    /usr/bin/sudo -n /sbin/shutdown -h now
    sleep $pause
done
HOOK
    chmod +x "$hook"
    export ACTIONS_RUNNER_HOOK_JOB_STARTED="$hook"
    # The runner takes it from here, and removes it before the job starts. As an argument, every program could read it.
    IFS= read -r ACTIONS_RUNNER_INPUT_JITCONFIG || true
    [[ -n "$ACTIONS_RUNNER_INPUT_JITCONFIG" ]] || fail "No registration arrived."
    export ACTIONS_RUNNER_INPUT_JITCONFIG
    cd "$runner"
    ./run.sh < /dev/null || status=$?
    # virtual-mac.sh knows this number.
    [[ ! -e "$other" ]] || { echo "FAILED: GitHub gave the virtual Mac another job. No step of it ran." >&2; exit 3; }
    exit "$status"
}

command="${1:-}"
[[ "$command" =~ ^(take|prepare|prepare-app|shutdown|closed|run)$ ]] || fail "Unknown command: $command"
shift
if [[ "$command" == shutdown ]]; then
    sync
    exec sudo -n shutdown -h now
fi
"$command" "$@"
