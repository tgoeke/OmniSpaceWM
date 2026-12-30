#!/bin/bash
# Runs the waiting check of GitHub in a virtual Mac without a window, and deletes that Mac. See docs/virtual-mac.md.
# Usage: virtual-mac.sh check         does the one waiting check of a push of the tools to any branch
#        virtual-mac.sh check-app     does the one waiting check of a push of the app, OmniSpaceWM, to any branch
#        virtual-mac.sh prepare       makes the prepared image from the downloaded one, once
#        virtual-mac.sh prepare-app   makes the one for the app from the prepared image, once
#        virtual-mac.sh clean         only removes what a crashed run left. The others do that first, too
#
# Times are like 30s, 5m or 1h.
# VIRTUAL_MAC_FOLDER         Everything is in it, and nothing outside is deleted. It must be named OmniSpaceWM-virtual-macs.
#                            Default: /Volumes/RazerStore/OmniSpaceWM-virtual-macs
# VIRTUAL_MAC_REPOSITORY     Default: tgoeke/OmniSpaceWM. For another one, `prepare-app` makes an image of its own
# VIRTUAL_MAC_LABEL          The value of the repository variable CHECK_RUNNER, or APP_CHECK_RUNNER for the app.
#                            Default: ospark-virtual-mac, or omnispacewm-virtual-mac for the app. Another one for the app must
#                            also be in app-check.yml, which names it
# VIRTUAL_MAC_SOFTNET        The program that closes the network. Default: /usr/local/libexec/omnispacewm/softnet
# VIRTUAL_MAC_BLOCK          More addresses to block, as a comma-separated list like 203.0.113.7/32. Default: none
# VIRTUAL_MAC_FREE_SPACE     In GiB. With less, nothing starts. Default: 200
# VIRTUAL_MAC_ANSWER_LIMIT   For each answer of GitHub or Tart. Default: 1m
# VIRTUAL_MAC_COPY_LIMIT     For copying the image. Default: 5m
# VIRTUAL_MAC_START_LIMIT    Until the virtual Mac answers. Default: 5m
# VIRTUAL_MAC_NETWORK_LIMIT  Until it reaches the internet. Default: 1m
# VIRTUAL_MAC_WEB_LIMIT      For one question to the internet in that time. Default: 10s
# VIRTUAL_MAC_PROBE_LIMIT    For each try to reach this Mac or the router from inside. Default: 3s
# VIRTUAL_MAC_PORTS          The ports that are tried there, besides a ping. Default: 22 53 80 443 445 5900
# VIRTUAL_MAC_RETRY          Inside, between two questions to the internet, or two tries to shut down. Default: 1s
# VIRTUAL_MAC_PUBLIC         An address on the internet that answers a ping. Default: 1.1.1.1
# VIRTUAL_MAC_PICKUP_LIMIT   Until GitHub gives it the job. Default: 5m
# VIRTUAL_MAC_JOB_LIMIT      For the job, which has a limit of its own in the workflow. Default: 40m, or 100m for the app
# VIRTUAL_MAC_RESULT_LIMIT   Until GitHub shows the result. Default: 2m
# VIRTUAL_MAC_STOP_LIMIT     For shutting down, before it is switched off. Default: 30s
# VIRTUAL_MAC_DELETE_LIMIT   For deleting it, because Tart needs a moment after it ended. Default: 1m
# VIRTUAL_MAC_PAUSE          Between two questions. Default: 5s
# VIRTUAL_MAC_REMOVE_TRIES, VIRTUAL_MAC_REMOVE_PAUSE   How often to try to remove the registration, and the time between.
#                            Default: 20, 15s
# VIRTUAL_MAC_ABSENT_TRIES   If GitHub never answered the registration, so often in a row it must be missing in the list.
#                            Default: 3
# Only for `prepare` and `prepare-app`:
# VIRTUAL_MAC_CPUS, VIRTUAL_MAC_MEMORY   Processors, and memory in MiB. Default: 6, 16384
# Only for `prepare`:
# VIRTUAL_MAC_SOURCE         The downloaded image. Default: ghcr.io/cirruslabs/macos-golden-gate-xcode:27.3
# VIRTUAL_MAC_DIGEST         What the downloaded image must be, because its makers can change what the name means.
#                            Default: see below
# VIRTUAL_MAC_DNS            Name servers on the internet, because it may not ask this Mac. Default: 1.1.1.1 9.9.9.9
# VIRTUAL_MAC_RUNNER, VIRTUAL_MAC_RUNNER_CHECKSUM   Version and SHA-256 of GitHub's runner. Default: see below
# VIRTUAL_MAC_PART           In MB. The runner is sent in such parts, because the channel of Tart breaks if it gets 87 MB at
#                            once. Default: 10
# VIRTUAL_MAC_PREPARE_LIMIT  For the changes inside. Default: 10m
# Only for `prepare-app`:
# VIRTUAL_MAC_DISPLAY        The size of its display in pixels. Default: 1920x1080, because a test fails on a smaller one
# VIRTUAL_MAC_APP_BRANCH     The branch of the app that says which Swift and which tools it needs. Default: dev
# VIRTUAL_MAC_APP_PREPARE_LIMIT   For downloading and installing them inside. Default: 1h
# VIRTUAL_MAC_LIX, VIRTUAL_MAC_LIX_CHECKSUM, VIRTUAL_MAC_LIX_INSTALLER_CHECKSUM   Version and SHA-256 of Lix, the Nix that the
#                            app uses, and the SHA-256 of its installer. Default: see below
# VIRTUAL_MAC_SOUND, VIRTUAL_MAC_SOUND_CHECKSUM   Version and SHA-256 of BlackHole, a sound output that nobody hears. The
#                            virtual Mac has no other, and a test needs one. Default: see below
# VIRTUAL_MAC_SOUND_LIMIT    Until macOS uses it. Default: 30s
set -euo pipefail
umask 077
scripts="$(cd "$(dirname "$0")" && pwd)"
folder="${VIRTUAL_MAC_FOLDER:-/Volumes/RazerStore/OmniSpaceWM-virtual-macs}"
usual_repository=tgoeke/OmniSpaceWM
repository="${VIRTUAL_MAC_REPOSITORY:-$usual_repository}"
softnet="${VIRTUAL_MAC_SOFTNET:-/usr/local/libexec/omnispacewm/softnet}"
# The program in the archive of Softnet 0.26.0. Another version needs another checksum here.
softnet_checksum=2ea5572268f814317bc3944d1352032f1f4dafe00bfe453eefc64e9dc32627a3
runner_version="${VIRTUAL_MAC_RUNNER:-2.339.1}"
runner_checksum="${VIRTUAL_MAC_RUNNER_CHECKSUM:-7858ee3f0b31047857e4d2a5ab1858ac57dc585152033cc3c806434376826962}"
source_image="${VIRTUAL_MAC_SOURCE:-ghcr.io/cirruslabs/macos-golden-gate-xcode:27.3}"
source_digest="${VIRTUAL_MAC_DIGEST:-sha256:94b7a957fc748b3e0a8c70a13f51bd81500cd7114b08669525b50446275fc896}"
# Both as in .github/actions of the app.
lix_version="${VIRTUAL_MAC_LIX:-2.96.0}"
lix_checksum="${VIRTUAL_MAC_LIX_CHECKSUM:-8926d62bbf73af935ba75b0775861c52725f8be8e6600e81e200083ea87fa448}"
lix_installer_checksum="${VIRTUAL_MAC_LIX_INSTALLER_CHECKSUM:-3c71fdcfeddac8fa075b626b6e0ddd9ba73af930e47b4fa027e22c7279f596ae}"
sound_version="${VIRTUAL_MAC_SOUND:-0.7.1}"
sound_checksum="${VIRTUAL_MAC_SOUND_CHECKSUM:-57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf}"
tools_base=ospark-base
# Only a copy with such a name is ever deleted: the number of the run, or 0 while preparing, and a random part. Those for the
# app have it too.
pattern='^ospark-check-([0-9]+)-[0-9a-f]{8}$'
copies="$folder/copies"
tart="$folder/tools/tart.app/Contents/MacOS/tart"
export TART_HOME="$folder/tart"
# Tart would otherwise delete images by itself when space is short.
export TART_NO_AUTO_PRUNE=1
# With these, gh would show the registration.
unset GH_DEBUG DEBUG
copy="" guest="" watcher="" job="" part="" before=()

fail() {
    # What stopped the virtual Mac is the reason of every failure after it.
    [[ -z "$copy" || ! -s "$copies/$copy/opened" ]] || set -- "$(< "$copies/$copy/opened")"
    echo "FAILED: $1" >&2
    exit 1
}
say() { echo "- $1"; }

command="${1:-}"
[[ $# == 1 && "$command" =~ ^((check|prepare)(-app)?|clean)$ ]] || fail "Usage: virtual-mac.sh check|check-app|prepare|prepare-app|clean"
# Both are checked on every branch that has their workflow.
if [[ "$command" == *-app ]]; then
    base=omnispacewm-base workflow=app-check.yml usual_label=omnispacewm-virtual-mac usual_job_limit=100m variable=APP_CHECK_RUNNER
    # It has the source of the app and what that installed, so another repository gets another image.
    [[ "$repository" == "$usual_repository" ]] || base+="-${repository/\//.}"
else
    base="$tools_base" workflow=check.yml usual_label=ospark-virtual-mac usual_job_limit=40m variable=CHECK_RUNNER
fi
label="${VIRTUAL_MAC_LABEL:-$usual_label}"

# Usage: seconds NAME DEFAULT   Turns a setting like 30m into seconds.
seconds() {
    local name="VIRTUAL_MAC_$1" text
    text="${!name:-$2}"
    [[ "$text" =~ ^([1-9][0-9]*)([smh])$ ]] || fail "$name must be like 30m or 45s, not $text."
    case "${BASH_REMATCH[2]}" in
        s) echo "${BASH_REMATCH[1]}" ;;
        m) echo $((BASH_REMATCH[1] * 60)) ;;
        h) echo $((BASH_REMATCH[1] * 3600)) ;;
    esac
}
# Usage: number NAME DEFAULT
number() {
    local name="VIRTUAL_MAC_$1" text
    text="${!name:-$2}"
    [[ "$text" =~ ^[1-9][0-9]*$ ]] || fail "$name must be a number, not $text."
    echo "$text"
}
answer_limit="$(seconds ANSWER_LIMIT 1m)"
copy_limit="$(seconds COPY_LIMIT 5m)"
start_limit="$(seconds START_LIMIT 5m)"
network_limit="$(seconds NETWORK_LIMIT 1m)"
web_limit="$(seconds WEB_LIMIT 10s)"
probe_limit="$(seconds PROBE_LIMIT 3s)"
pickup_limit="$(seconds PICKUP_LIMIT 5m)"
job_limit="$(seconds JOB_LIMIT "$usual_job_limit")"
retry="$(seconds RETRY 1s)"
result_limit="$(seconds RESULT_LIMIT 2m)"
stop_limit="$(seconds STOP_LIMIT 30s)"
delete_limit="$(seconds DELETE_LIMIT 1m)"
prepare_limit="$(seconds PREPARE_LIMIT 10m)"
pause="$(seconds PAUSE 5s)"
remove_tries="$(number REMOVE_TRIES 20)"
absent_tries="$(number ABSENT_TRIES 3)"
((absent_tries <= remove_tries)) || fail "VIRTUAL_MAC_ABSENT_TRIES must not be more than VIRTUAL_MAC_REMOVE_TRIES."
remove_pause="$(seconds REMOVE_PAUSE 15s)"
free_space="$(number FREE_SPACE 200)"
cpus="$(number CPUS 6)"
memory="$(number MEMORY 16384)"
part_size="$(($(number PART 10) * 1000000))"
read -r -a ports <<< "${VIRTUAL_MAC_PORTS:-22 53 80 443 445 5900}"
[[ ${#ports[@]} -gt 0 && "${ports[*]}" =~ ^[0-9\ ]+$ ]] || fail "VIRTUAL_MAC_PORTS must be numbers, not ${ports[*]:-empty}."
public="${VIRTUAL_MAC_PUBLIC:-1.1.1.1}"
[[ "$public" =~ ^[0-9.]+$ ]] || fail "VIRTUAL_MAC_PUBLIC must be an address, not $public."
# Without these, Softnet lets only the internet through, and this Mac. The list names everything at home, and this Mac.
blocked=@host,0.0.0.0/8,10.0.0.0/8,100.64.0.0/10,127.0.0.0/8,169.254.0.0/16,172.16.0.0/12,192.168.0.0/16,224.0.0.0/3
if [[ -n "${VIRTUAL_MAC_BLOCK:-}" ]]; then
    [[ "$VIRTUAL_MAC_BLOCK" =~ ^[0-9.]+/[0-9]+(,[0-9.]+/[0-9]+)*$ ]] || fail "VIRTUAL_MAC_BLOCK must be like 203.0.113.7/32,198.51.100.0/24."
    blocked+=",$VIRTUAL_MAC_BLOCK"
fi
repository_form='^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$'
[[ "$repository" =~ $repository_form ]] || fail "VIRTUAL_MAC_REPOSITORY must be like owner/name."
# Without anything that a shell could read in another way. In an address, + must be %2B. virtual-mac-guest.sh asks the same.
branch_form='^[A-Za-z0-9_+=,@][A-Za-z0-9._/+=,@-]*$'
# Capital letters would not match below, and a label of GitHub's own Macs must never lead here.
[[ "$label" =~ ^[a-z0-9-]*virtual-mac$ ]] || fail "VIRTUAL_MAC_LABEL must be in small letters and end with virtual-mac."

# Ends a program after so many seconds, with status 124, and waits until it is gone. An alarm in the program itself is not
# enough, because gh ignores it. A signal that this script ignores stays ignored.
watchdog='
    my ($limit, $late, $stop, $child) = (shift, 0, 0, 0);
    my @signals = grep { ($SIG{$_} // "") ne "IGNORE" } qw(INT TERM HUP);
    $SIG{ALRM} = sub { $late = 1; kill "KILL", $child if $child };
    # One can come before there is a program to end.
    for my $signal (@signals) { $SIG{$signal} = sub { $stop = 1; kill "KILL", $child if $child } }
    defined($child = fork) or die "fork: $!";
    if (!$child) {
        $SIG{$_} = "DEFAULT" for @signals;
        exit 143 if $stop;
        exec { $ARGV[0] } @ARGV or do { warn "$ARGV[0]: $!"; exit 127 };
    }
    kill "KILL", $child if $stop;
    alarm $limit;
    while (waitpid($child, 0) != $child) { die "waitpid: $!" unless $!{EINTR} }
    exit($late ? 124 : $? & 127 ? 128 + ($? & 127) : $? >> 8);'
# Usage: limited SECONDS COMMAND ...   Descriptor 9 is the lock. No program that could outlive this script may keep it, except
# for the one that copies. With wrap=exec, it takes the place of the shell, so that its number is the one to stop.
limited() { ${wrap:-} perl -e "$watchdog" "$@" 9>&-; }
api() { limited "$answer_limit" gh api "$@" < /dev/null; }
# In the background, because a signal waits for a program in the foreground.
nap() {
    sleep "$1" 9>&- &
    wait $! || true
}
# Usage: alive NUMBER   Only programs that this shell started and that still run. Another one can get the number of one that
# ended.
alive() { [[ -n "$1" && $'\n'"$(jobs -rp)"$'\n' == *$'\n'"$1"$'\n'* ]]; }

# The folder must be the right one, because things in it are deleted. A link could lead to another place.
open_folder() {
    [[ "$folder" == /*/OmniSpaceWM-virtual-macs ]] || fail "VIRTUAL_MAC_FOLDER must be a full path that ends with OmniSpaceWM-virtual-macs."
    [[ -d "$folder" ]] || fail "$folder is missing. Is the drive connected? To check on GitHub's Macs again, remove the variable CHECK_RUNNER of the repository. Without APP_CHECK_RUNNER, the check of the app fails."
    # Tart itself deletes what it finds in tmp.
    local path
    for path in "$folder" "$copies" "$folder/lock" "$folder/download" "$TART_HOME" "$TART_HOME"/{vms,tmp,cache}; do
        [[ ! -L "$path" ]] || fail "$path is a link, so nothing was changed."
    done
    # Also not further up.
    for path in "$folder" "$TART_HOME"; do
        [[ ! -d "$path" || "$(cd "$path" && pwd -P)" == "$path" ]] || fail "$path is really in another place, so nothing was changed. Give the path without links."
    done
    [[ -x "$tart" ]] || fail "Tart is missing: $tart"
    mkdir -p "$copies"
    # macOS releases the lock when this script ends, also after a crash.
    exec 9>> "$folder/lock"
    /usr/bin/lockf -s -t 0 9 || fail "Another run uses the virtual Mac now. Nothing was changed."
}

# Prints it in GiB, or nothing.
read_space() { limited "$answer_limit" /bin/df -g "$folder" | awk 'NR == 2 && $4 ~ /^[0-9]+$/ { print $4 }'; }
enough_space() {
    local free
    free="$(read_space)" || free=""
    [[ -n "$free" ]] || fail "The free space of the drive could not be read."
    ((free >= free_space)) || fail "The drive has $free GiB free, and VIRTUAL_MAC_FREE_SPACE wants $free_space GiB."
}

# Softnet starts with administrator rights, so nobody else may be able to replace it.
check_softnet() {
    local path="$softnet" owner mode
    [[ "$softnet" == /*/softnet && -f "$softnet" ]] ||
        fail "Softnet is not installed, so the virtual Mac could reach the home network. Nothing was started. See docs/virtual-mac.md."
    while :; do
        [[ ! -L "$path" ]] || fail "$path is a link, so Softnet is not used."
        read -r owner mode < <(/usr/bin/stat -f '%u %Lp' "$path") || fail "$path could not be examined."
        [[ "$owner" == 0 && $((8#$mode & 8#22)) == 0 ]] || fail "Somebody else than the administrator can change $path, so Softnet is not used."
        [[ "$path" != / ]] || break
        path="$(dirname "$path")"
    done
    # Only root and administrators may start it, with the rights of root.
    [[ "$(/usr/bin/stat -f '%u:%g %Mp%Lp' "$softnet")" == "0:80 4750" && -x "$softnet" ]] || fail "Softnet does not have its rights, so nothing was started. See docs/virtual-mac.md."
    [[ "$(checksum "$softnet")" == "$softnet_checksum" ]] || fail "$softnet is not the version that was checked, so it is not used."
}

# --- What is left of a run, and only of a run ---

# A copy is ours if its name fits, and this script wrote it down before making it.
ours() { [[ "$1" =~ $pattern && -d "$copies/$1" && ! -L "$copies/$1" ]]; }

# Our own virtual Mac ends before it is deleted, because Tart deletes none that runs.
end_guest() {
    local started=$SECONDS
    while alive "$guest"; do
        if ((SECONDS - started >= stop_limit)); then
            kill -9 "$guest" 2> /dev/null || true
            break
        fi
        nap "$pause"
    done
    [[ -z "$guest" ]] || wait "$guest" 2> /dev/null || true
    guest=""
    if alive "$watcher"; then kill "$watcher"; wait "$watcher"; fi 2> /dev/null || true
    watcher=""
}

delete_copy() {
    local name="$1" place="$TART_HOME/vms/$1" started said
    ours "$name" || { echo "FAILED: $name was not made here, so it is not deleted." >&2; return 1; }
    [[ ! -L "$place" ]] || { echo "FAILED: $place is a link, so it is not deleted." >&2; return 1; }
    # Fails if it does not run any more.
    [[ ! -e "$place" ]] ||
        limited $((stop_limit + answer_limit)) "$tart" stop "$name" --timeout "$stop_limit" > /dev/null 2>&1 < /dev/null || true
    [[ "$name" != "$copy" ]] || end_guest
    if [[ ! -e "$place" ]]; then
        # Half of a copy can be in tmp. Tart deletes it at the start of an ordinary command, which this is.
        # Without --quiet, it would look into every disk. It goes on if it could not delete something, so that is looked at.
        said="$(limited "$answer_limit" "$tart" list --quiet --source local 2>&1 > /dev/null < /dev/null)" &&
            [[ -z "$(/bin/ls -A "$TART_HOME/tmp" 2>&1)" ]] && return 0
        echo "FAILED: half of a copy could be left in $TART_HOME/tmp. Tart says: ${said:-nothing}" >&2
        return 1
    fi
    started=$SECONDS
    while :; do
        said="$(limited "$answer_limit" "$tart" delete "$name" < /dev/null 2>&1)" || true
        [[ -e "$place" ]] || break
        ((SECONDS - started < delete_limit)) || { echo "FAILED: the virtual Mac $name could not be deleted: $said" >&2; return 1; }
        nap "$pause"
    done
    say "The virtual Mac $name is deleted"
}

# Usage: note TEXT   About the runner of this copy. In one step, so that a crash never leaves half of it.
note() {
    echo "$1" > "$copies/$copy/registered.new"
    mv "$copies/$copy/registered.new" "$copies/$copy/registered"
}

# GitHub removes the runner itself after its job. It keeps one that was stopped halfway until the run is cancelled.
# The note says in which repository, and which number GitHub gave it, if the answer arrived.
remove_runner() {
    local name="$1" run repository="" noted="" try id said has_job absent=0
    local by_hand="Look at $copies/$name/registered, and on GitHub under Settings, Actions, Runners. If a runner $name is there, remove it. Then delete the folder $copies/$name."
    [[ "$name" =~ $pattern ]] || return 1
    run="${BASH_REMATCH[1]}"
    read -r repository noted < "$copies/$name/registered" || true
    [[ "$repository" =~ $repository_form && "$noted" =~ ^[0-9]*$ ]] ||
        { echo "FAILED: the note about the runner $name cannot be read, so it is not removed. $by_hand" >&2; return 1; }
    for ((try = 1; try <= remove_tries; try++)); do
        id=""
        if [[ -n "$noted" ]]; then
            if said="$(api "repos/$repository/actions/runners/$noted" --jq .name 2> /dev/null)"; then
                [[ "$said" == "$name" ]] ||
                    { echo "FAILED: runner $noted on GitHub is not $name, so it is not removed. $by_hand" >&2; return 1; }
                id="$noted"
            elif [[ "$(jq -r .status <<< "$said" 2> /dev/null)" == 404 ]]; then
                say "The runner $name is not registered any more"
                return 0
            fi
        elif id="$(api --paginate "repos/$repository/actions/runners?per_page=100" --jq ".runners[] | select(.name == \"$name\") | .id")"; then
            # Without an answer to the registration, GitHub could still be making it.
            [[ -z "$id" ]] || absent=-1
            absent=$((absent + 1))
            if ((absent >= absent_tries)); then
                say "The runner $name is not registered"
                return 0
            fi
        fi
        if [[ "$id" =~ ^[0-9]+$ ]]; then
            # Only if this runner has the job. A run that still waits stays as it is.
            has_job="$(api --paginate "repos/$repository/actions/runs/$run/jobs?per_page=100" \
                --jq ".jobs[] | select(.status == \"in_progress\" and .runner_name == \"$name\") | .id")" || has_job=""
            if [[ -n "$has_job" && $try == 1 ]]; then
                say "Asking GitHub to cancel the run"
                api -X POST "repos/$repository/actions/runs/$run/cancel" > /dev/null || true
            elif [[ -n "$has_job" ]]; then
                # This way does not wait for an answer of the runner, which is gone.
                api -X POST "repos/$repository/actions/runs/$run/force-cancel" > /dev/null 2>&1 || true
            fi
            if api -X DELETE "repos/$repository/actions/runners/$id" > /dev/null 2>&1; then
                say "The registration of $name is removed"
                return 0
            fi
        fi
        ((try == remove_tries)) || nap "$remove_pause"
    done
    echo "FAILED: the runner $name could not be removed. The next start tries it again. If that does not help: $by_hand" >&2
    return 1
}

# Everything of one copy. What could not be removed stays written down for the next start.
remove() {
    local name="$1" status=0
    delete_copy "$name" || status=1
    [[ ! -e "$copies/$name/registered" ]] || remove_runner "$name" || status=1
    [[ $status == 0 ]] || return 1
    rm -f "${copies:?}/${name:?}/registered" "${copies:?}/${name:?}/registered.new" "${copies:?}/${name:?}/opened" "${copies:?}/${name:?}/tart.log"
    rmdir "${copies:?}/${name:?}"
}

leftovers() {
    local path name
    for path in "$copies"/*; do
        [[ -e "$path" || -L "$path" ]] || continue
        name="${path##*/}"
        ours "$name" || fail "$path was not made here. Look at it, and delete it yourself."
        say "An earlier run ended without cleaning up: $name"
        remove "$name" || fail "Not everything of the earlier run could be removed, so nothing was started."
    done
    for path in "$folder/download"/ospark-runner-part.*; do
        # As mktemp names them.
        [[ -f "$path" && ! -L "$path" && "${path##*/}" =~ ^ospark-runner-part\.[A-Za-z0-9]{6}$ ]] || continue
        rm -f "${path:?}"
        say "A download that was interrupted is deleted"
    done
    for path in "$TART_HOME/vms"/ospark-check-*; do
        [[ ! -e "$path" ]] || say "Not deleted, because no run wrote it down: ${path##*/}"
    done
}

finish() {
    local status=$?
    trap - EXIT
    # A second Ctrl-C must not leave anything behind.
    trap '' INT TERM HUP
    set +e
    [[ -z "$part" ]] || rm -f "${part:?}"
    if [[ -n "$copy" ]]; then
        if alive "$job"; then
            kill "$job"
            # One that is stopped would never notice.
            kill -CONT "$job"
            wait "$job"
        fi 2> /dev/null
        remove "$copy" || status=1
    fi
    exit "$status"
}

# --- The virtual Mac ---

# Usage: make_copy RUN IMAGE
make_copy() {
    local name
    name="ospark-check-$1-$(openssl rand -hex 4)"
    [[ "$name" =~ $pattern && ! -e "$TART_HOME/vms/$name" ]] || fail "There is no name for the copy."
    # Written down first, so that also a half-made copy is found again.
    mkdir "$copies/$name"
    copy="$name"
    # It keeps the lock, so that nothing is cleaned up while it still copies, even if this script is gone.
    perl -e "$watchdog" "$copy_limit" "$tart" clone "$2" "$copy" < /dev/null || fail "The image could not be copied."
}

# Usage: start_copy OPTIONS OF TART   Starts it with the words in `before`. No window, sound or clipboard, and never a
# shared folder.
start_copy() {
    "${before[@]}" "$tart" run "$copy" --no-graphics --no-audio --no-clipboard --no-usb-accessories "$@" \
        < /dev/null > "$copies/$copy/tart.log" 2>&1 9>&- &
    guest=$!
    # Without options, there is no network.
    [[ $# == 0 ]] || watch_network
    local started=$SECONDS
    # Through a channel of Tart that needs no network.
    until limited "$answer_limit" "$tart" exec "$copy" /usr/bin/true < /dev/null > /dev/null 2>&1; do
        still_watched
        alive "$guest" || { cat "$copies/$copy/tart.log" >&2; fail "The virtual Mac did not start."; }
        ((SECONDS - started < start_limit)) || fail "The virtual Mac did not answer in time."
        nap "$pause"
    done
    limited "$answer_limit" "$tart" exec -i "$copy" /bin/bash -c 'cat > "$HOME/virtual-mac-guest.sh"' < "$scripts/virtual-mac-guest.sh" ||
        fail "The virtual Mac did not take the script."
}
# What comes from inside could have commands for the terminal in it. Only plain text gets through.
printable() {
    # Alone, because bash would otherwise leave a copy of the lock to the program.
    exec 9>&-
    exec /usr/bin/env LC_ALL=C /usr/bin/tr -u -cd '\11\12\40-\176'
}
# Usage: inside LIMIT COMMAND ARGUMENTS   Runs a command of virtual-mac-guest.sh there. Never give a secret as an argument.
inside() {
    local command=("$tart" exec -i "$copy" /bin/bash -c 'exec /bin/bash "$HOME/virtual-mac-guest.sh" "$@"' guest "${@:2}")
    if [[ -n "${wrap:-}" ]]; then
        limited "$1" "${command[@]}" > >(printable) 2>&1
    else
        # Not even the shell of this pipe may keep the lock.
        { exec 9>&-; limited "$1" "${command[@]}"; } 2>&1 | printable
    fi
}

# --- The network of this Mac ---

# Every network that this Mac is in or has a route to, also through a VPN, and the two addresses must be in the list. Only the
# way to the internet is not looked at.
# Prints the interfaces that are not.
outside() {
    { echo "= interfaces" && /sbin/ifconfig && printf '%s:\n\tinet %s netmask 0xffffffff\n' router "$router" address "$own" &&
        echo "= routes" && /usr/sbin/netstat -rn -f inet; } | perl -e '
        sub number { my $number = 0; $number = $number * 256 + $_ for split /\./, shift; $number }
        my @blocked = map { m{^([0-9.]+)/([0-9]+)$} ? [split m{/}] : () } split /,/, shift;
        sub look {
            my ($name, $address, $mask) = @_;
            my $first = number($address) & $mask;
            my $last = $first | (~$mask & 0xffffffff);
            print "$name\n" unless grep {
                my ($start, $size) = (number($_->[0]), 2 ** (32 - $_->[1]));
                $start -= $start % $size;
                $start <= $first && $last < $start + $size;
            } @blocked;
        }
        my ($part, $interface, $networks, $default) = ("", "", 0, 0);
        while (<STDIN>) {
            if (/^= (\w+)$/) { $part = $1; next }
            if ($part eq "interfaces") {
                $interface = $1 if /^([^\s:]+):/;
                next unless /^\s+inet\s/;
                if (!/^\s+inet ([0-9.]+)(?: --> ([0-9.]+))? netmask 0x([0-9a-f]{8})\s/) { print "$interface (unreadable)\n"; next }
                my ($mask, @addresses) = (hex $3, grep defined, $1, $2);
                $networks++;
                look($interface, $_, $mask) for @addresses;
                next;
            }
            next if /^\s*$/ or /^(Routing tables|Internet:|Destination\s.*)$/;
            my ($to, undef, $flags, $where) = split;
            $where = "unknown" unless defined $where;
            if ($to eq "default") { $default++; next }
            # macOS made these from another route, which is looked at itself.
            next if defined $flags && $flags =~ /W/;
            if ($to !~ m{^([0-9]{1,3}(?:\.[0-9]{1,3}){0,3})(?:/([0-9]{1,2}))?$}) { print "$where (unreadable route)\n"; next }
            my ($address, $size) = ($1, $2);
            my @numbers = split /\./, $address;
            # netstat leaves out zeros at the end, and the size if it is the usual one of such an address.
            $size = $flags =~ /H/ ? 32 : $numbers[0] < 128 ? 8 : $numbers[0] < 192 ? 16 : 24 unless defined $size;
            push @numbers, 0 while @numbers < 4;
            look("$where (route)", join(".", @numbers), $size ? 0xffffffff << (32 - $size) & 0xffffffff : 0);
        }
        # Those two, at least one more, and a way to the internet.
        print "unknown\n" if $networks < 3 || !$default;' "$blocked"
}

# Usage: answers ADDRESS   Asks from here what the virtual Mac asks from inside.
answers() {
    local port said
    ! LC_ALL=C /sbin/ping -c 2 -t "$probe_limit" "$1" > /dev/null 2>&1 || return 0
    for port in "${ports[@]}"; do
        ! said="$(LC_ALL=C /usr/bin/nc -v -n -z -G "$probe_limit" "$1" "$port" 2>&1)" || return 0
        [[ "$said" != *"Connection refused" ]] || return 0
    done
    return 1
}

# Prints how this Mac reaches the internet: router, interface and its own address there. Nothing without a network.
way_out() {
    local router interface
    read -r router interface < <(/sbin/route -n get default 2> /dev/null |
        awk '$1 == "gateway:" { router = $2 } $1 == "interface:" { print (router == "" ? "none" : router), $2 }') || return 0
    echo "$router $interface $(/usr/sbin/ipconfig getifaddr "$interface")"
}

# Sets way, router and own, which are never printed, and stops if the virtual Mac could reach a network that is not blocked.
read_network() {
    local wrong
    way="$(way_out)"
    read -r router _ own <<< "$way" || true
    [[ "$router" =~ ^[0-9.]+$ && "$own" =~ ^[0-9.]+$ ]] || fail "The addresses of this Mac and its router could not be read, so the closed network could not be tried."
    wrong="$(outside)" || fail "The networks of this Mac could not be read."
    [[ -z "$wrong" ]] || fail "The virtual Mac could reach a network of this Mac that is not in the list of blocked ones: $(sort -u <<< "$wrong" | xargs). Add it to VIRTUAL_MAC_BLOCK, or leave that network."
}

# Since read_network, because Softnet keeps the list with which it started. Without any network, nothing is open.
still_closed() {
    local wrong now
    now="$(way_out)" || now=""
    [[ -z "$now" || "$now" == "$way" ]] || fail "The way of this Mac to the internet changed while the virtual Mac worked, perhaps through a VPN, so it is stopped. Start again."
    wrong="$(outside)" || fail "The networks of this Mac could not be read."
    # Without <<<, which needs space for a temporary file.
    wrong="$(printf '%s\n' "$wrong" | awk 'NF && $0 != "unknown"' | sort -u | xargs)" || fail "The networks of this Mac could not be read."
    [[ -z "$wrong" ]] || fail "The virtual Mac could now reach a network of this Mac that is not blocked, so it is stopped: $wrong. Leave that network, or add it to VIRTUAL_MAC_BLOCK."
}

# From the start of the virtual Mac to its end, whatever else this script waits for. It ends the virtual Mac itself, also if
# this script is gone.
watch_network() {
    (
        exec 9>&-
        # Nothing may end it before the virtual Mac is ended.
        set +e
        # Nothing here may wait for the drive either, because it could hang. Tart is on it, and without this, `fail` looks there.
        name="$copy" copy="" wrong=""
        while kill -0 $$ 2> /dev/null; do
            wrong="$(still_closed 2>&1)" || break
            nap "$pause"
        done
        # In the background, for the same reason.
        [[ -z "$wrong" ]] || echo "${wrong#FAILED: }" > "$copies/$name/opened" &
        # By now, another program could have the number.
        [[ "$(/bin/ps -ww -o command= -p "$guest")" != *" run $name "* ]] || kill -9 "$guest"
    ) > /dev/null 2>&1 &
    watcher=$!
}
still_watched() {
    # Without a network, there is nothing to watch.
    [[ -n "$watcher" ]] || return 0
    [[ ! -s "$copies/$copy/opened" ]] && alive "$watcher" || fail "The network of this Mac is not watched any more, so the virtual Mac is stopped."
}

# The virtual Mac must get no answer from these two, and that only means something if they do answer.
look_at_network() {
    local stealth
    read_network
    answers "$router" || fail "The router does not answer this Mac on any of the ways that are tried, so its silence inside would prove nothing. Set VIRTUAL_MAC_PORTS to a port on which it answers."
    answers "$own" || fail "This Mac does not answer at its own address, so its silence inside would prove nothing. Does a firewall block it?"
    # Asking itself, a Mac answers even then.
    stealth="$(/usr/libexec/ApplicationFirewall/socketfilterfw --getstealthmode)" || stealth="unknown"
    [[ "$stealth" == *"is off"* ]] || fail "The firewall of this Mac could be in stealth mode, in which it answers nobody, so its silence inside would prove nothing. It says: $stealth"
}

# --- The run on GitHub ---

# Every waiting job that GitHub could give to our runner, as "RUN JOB". One without a label counts too, to be safe.
waiting_jobs() {
    local status run some runs=""
    for status in queued in_progress waiting pending requested; do
        some="$(api --paginate "repos/$repository/actions/runs?status=$status&per_page=100" --jq '.workflow_runs[].id')" ||
            fail "GitHub did not list the runs."
        runs+="$some"$'\n'
    done
    for run in $(sort -u <<< "$runs"); do
        [[ "$run" =~ ^[0-9]+$ ]] || fail "GitHub gave a run without a number."
        api --paginate "repos/$repository/actions/runs/$run/jobs?per_page=100" --jq ".jobs[]
            | select(.status != \"completed\" and .status != \"in_progress\")
            | select(([.labels[] | ascii_downcase] - [\"$label\", \"self-hosted\", \"macos\", \"arm64\"]) == [])
            | \"\\(.run_id) \\(.id)\"" || fail "GitHub did not list the jobs of run $run."
    done
}

# Sets run, attempt, waiting_job, branch and commit to those of the one waiting check, or stops.
choose_run() {
    local waiting facts wrong tip place
    waiting="$(waiting_jobs)"
    [[ -n "$waiting" ]] || fail "No check waits for this virtual Mac. Is the variable $variable of the repository $label? It counts only for runs that start later."
    [[ "$waiting" != *$'\n'* ]] || fail "More than one job could take this runner, so nothing was started. Cancel all but one on GitHub, in the runs: $(cut -d ' ' -f 1 <<< "$waiting" | sort -u | xargs)"
    read -r run waiting_job <<< "$waiting"
    facts="$(api "repos/$repository/actions/runs/$run")" || fail "GitHub did not describe run $run."
    wrong="$(jq -r --arg repository "$repository" --arg workflow ".github/workflows/$workflow" '
        if .event != "push" then "it was not started by a push"
        elif (.path | split("@")[0]) != $workflow then "it is another workflow"
        elif .repository.full_name != $repository or .head_repository.full_name != $repository then "it comes from another repository"
        elif .actor.login != .repository.owner.login or .triggering_actor.login != .repository.owner.login then "it was not started by the owner"
        else "nothing" end' <<< "$facts")" || fail "The description of run $run could not be read."
    [[ "$wrong" == nothing ]] || fail "Run $run is refused: $wrong. No virtual Mac gets it."
    attempt="$(jq -r .run_attempt <<< "$facts")"
    [[ "$attempt" =~ ^[0-9]+$ ]] || fail "Run $run does not say which attempt it is."
    branch="$(jq -r '.head_branch // ""' <<< "$facts")"
    [[ "$branch" =~ $branch_form && "$branch" != *..* ]] || fail "Run $run is refused: the name of its branch has unusual characters. Letters, digits and . _ / + = , @ - can be used."
    commit="$(jq -r .head_sha <<< "$facts")"
    [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || fail "Run $run has no commit."
    # The full name leaves out a tag with the same name.
    tip="$(api "repos/$repository/git/ref/heads/${branch//+/%2B}" --jq .object.sha 2> /dev/null)" || tip=""
    [[ "$tip" =~ ^[0-9a-f]{40}$ ]] || fail "GitHub does not know the branch $branch, or did not answer."
    place="$(api "repos/$repository/compare/$tip...$commit" --jq .status)" || fail "GitHub did not confirm that commit ${commit:0:9} is on the branch $branch."
    [[ "$place" == identical || "$place" == behind ]] || fail "Run $run is refused: commit ${commit:0:9} is not on the branch $branch."
}

# --- The commands ---

checksum() { shasum -a 256 < "$1" | cut -d ' ' -f 1; }

prepare() {
    local archive="$folder/download/actions-runner-osx-arm64-$runner_version.tar.gz" dns image size sent
    [[ "$runner_version" =~ ^[0-9.]+$ && "$runner_checksum" =~ ^[0-9a-f]{64}$ ]] || fail "The version or checksum of the runner is not one."
    read -r -a dns <<< "${VIRTUAL_MAC_DNS:-1.1.1.1 9.9.9.9}"
    [[ ! -e "$TART_HOME/vms/$base" ]] || fail "There is a prepared image already. docs/virtual-mac.md says how to replace it."
    # Otherwise Tart would download it, which takes hours.
    limited "$answer_limit" "$tart" list --source oci --format json < /dev/null |
        jq -e --arg name "$source_image" 'any(.[]; .Name == $name)' > /dev/null || fail "$source_image is not downloaded. See docs/virtual-mac.md."
    [[ "$source_digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "VIRTUAL_MAC_DIGEST must be like sha256:…"
    image="$(limited "$answer_limit" "$tart" fqn "$source_image" < /dev/null)" || image=""
    [[ "$image" == *"@$source_digest" ]] || fail "$source_image is not the image that was checked, so it is not used: ${image:-unknown}"
    if [[ ! -e "$archive" ]]; then
        say "Downloading GitHub's runner $runner_version"
        mkdir -p "$folder/download"
        part="$(mktemp "$folder/download/ospark-runner-part.XXXXXX")"
        limited "$prepare_limit" curl -fsSL -o "$part" \
            "https://github.com/actions/runner/releases/download/v$runner_version/${archive##*/}" || fail "The runner could not be downloaded."
        [[ "$(checksum "$part")" == "$runner_checksum" ]] || fail "The download of the runner has another checksum, so it is not used."
        mv "$part" "$archive"
        part=""
    fi
    [[ "$(checksum "$archive")" == "$runner_checksum" ]] || fail "The runner has another checksum, so it is not used. Look at it, and delete it: $archive"

    say "Copying the downloaded image"
    make_copy 0 "$image"
    limited "$answer_limit" "$tart" set "$copy" --cpu "$cpus" --memory "$memory" < /dev/null || fail "Processors and memory could not be set."
    say "Starting it without a window, and without any network"
    # A cable that ends nowhere: Tart gets one end of a socket, and nothing reads the other.
    before=(perl -MSocket -MFcntl -e 'socketpair(my $one, my $other, AF_UNIX, SOCK_DGRAM, PF_UNSPEC) or die "socketpair: $!";
        for ($one, $other) { fcntl($_, F_SETFD, 0) or die "fcntl: $!" } exec @ARGV, "--net-fd=" . fileno($one)')
    start_copy
    say "Preparing it"
    size="$(wc -c < "$archive")"
    for ((sent = 0; sent < size; sent += part_size)); do
        perl -e 'open(my $f, "<:raw", $ARGV[0]) or die; seek($f, $ARGV[1], 0); read($f, my $part, $ARGV[2]); binmode STDOUT; print $part' \
            "$archive" "$sent" "$part_size" | inside "$answer_limit" take || fail "The runner could not be sent."
    done
    inside "$prepare_limit" prepare "$runner_checksum" "${dns[@]}" < /dev/null || fail "The image could not be prepared."
    become_image
}

# Shuts the copy down, and gives it the name of the prepared image.
become_image() {
    local started said
    # The end of the channel is no fault here. What it said is shown if the virtual Mac goes on.
    said="$(inside "$answer_limit" shutdown < /dev/null 2>&1)" || true
    started=$SECONDS
    while alive "$guest"; do
        ((SECONDS - started < start_limit)) || fail "The virtual Mac did not shut down in time: $said"
        nap "$pause"
    done
    # One that crashed while it shut down must not become the image.
    wait "$guest" || fail "The virtual Mac did not end as it should: $?. The image was not made."
    still_watched
    limited "$answer_limit" "$tart" rename "$copy" "$base" < /dev/null || fail "The prepared image could not get its name."
    # Nothing has the name of the copy any more. This removes its note.
    remove "$copy"
    copy=""
    echo "The prepared image is ready: $base"
}

# Starts the copy with a network that is closed off, and tries that from inside. Needs router and own.
start_closed() {
    # Tart looks for softnet on PATH.
    before=(env "PATH=$(dirname "$softnet"):/usr/bin:/bin:/usr/sbin:/sbin")
    start_copy --net-softnet "--net-softnet-block=$blocked"
    # This Mac's address there, its other one, and the router: each with a ping and every port. Two more tries go to the
    # internet, and one to every device with IPv6.
    inside $((network_limit + answer_limit + (3 * (1 + ${#ports[@]}) + 3) * probe_limit)) \
        closed "$network_limit" "$web_limit" "$probe_limit" "$retry" "${ports[*]}" "$public" "$router" "$own" < /dev/null ||
        fail "The network of the virtual Mac is not as it should be, so it gets no job."
}

# From the image for the tools, which has the runner and the mark already. The rest comes from the internet, straight into the
# virtual Mac, so this Mac never opens it.
prepare_app() {
    local way router own commit text display="${VIRTUAL_MAC_DISPLAY:-1920x1080}" app_branch="${VIRTUAL_MAC_APP_BRANCH:-dev}" app_prepare_limit sound_limit
    # Only here, so that a mistake in them never keeps the other commands from cleaning up.
    app_prepare_limit="$(seconds APP_PREPARE_LIMIT 1h)"
    sound_limit="$(seconds SOUND_LIMIT 30s)"
    [[ "$display" =~ ^[1-9][0-9]*x[1-9][0-9]*$ ]] || fail "VIRTUAL_MAC_DISPLAY must be like 1920x1080, not $display."
    [[ "$app_branch" =~ $branch_form && "$app_branch" != *..* ]] || fail "VIRTUAL_MAC_APP_BRANCH must be the name of a branch."
    for text in "$lix_checksum" "$lix_installer_checksum" "$sound_checksum"; do
        [[ "$text" =~ ^[0-9a-f]{64}$ ]] || fail "The checksum of Lix, its installer or BlackHole is not one."
    done
    [[ "$lix_version/$sound_version" =~ ^[0-9.]+/[0-9.]+$ ]] || fail "The version of Lix or BlackHole is not one."
    [[ ! -e "$TART_HOME/vms/$base" ]] || fail "There is a prepared image for the app already. docs/virtual-mac.md says how to replace it."
    [[ -d "$TART_HOME/vms/$tools_base" ]] || fail "There is no prepared image to start from. Run \`virtual-mac.sh prepare\` first."
    # Its code runs in the image that every later check trusts, so the owner must have brought the branch to this commit. The full
    # name leaves out a tag with the same name.
    commit="$(api "repos/$repository/git/ref/heads/${app_branch//+/%2B}" --jq .object.sha 2> /dev/null)" || commit=""
    [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || fail "GitHub does not know the branch $app_branch, or did not answer."
    text="$(api "repos/$repository/activity?ref=refs/heads/${app_branch//+/%2B}&per_page=1" \
        --jq ".[] | \"\(.after) \((.actor.login // \"\" | ascii_downcase) == (\"${repository%%/*}\" | ascii_downcase))\"")" || fail "GitHub did not say who changed $app_branch last."
    [[ "$text" == "$commit "* ]] || fail "The image is not made, because GitHub does not say who brought $app_branch to commit ${commit:0:9}. Start again later."
    [[ "${text#* }" == true ]] || fail "The image is not made, because it was not the owner who brought $app_branch to commit ${commit:0:9}."
    look_at_network

    say "Copying the prepared image, and starting it without a window"
    make_copy 0 "$tools_base"
    # In pixels, because Tart would otherwise look at the display of this Mac for the sharpness.
    limited "$answer_limit" "$tart" set "$copy" --cpu "$cpus" --memory "$memory" --display "${display}px" < /dev/null ||
        fail "Processors, memory and display could not be set."
    start_closed
    say "Installing what commit ${commit:0:9} of the app needs. This downloads several GB"
    { wrap=exec inside "$app_prepare_limit" prepare-app "$repository" "$commit" "$lix_version" "$lix_checksum" "$lix_installer_checksum" \
        "$sound_version" "$sound_checksum" "$sound_limit" "$retry"; } < /dev/null 9>&- &
    job=$!
    while alive "$job"; do
        nap "$pause"
        still_watched
    done
    wait "$job" || fail "The image for the app could not be prepared."
    job=""
    become_image
}

check() {
    local way router own branch expected config response number started picked=no state status=0 result url problem=""
    [[ -d "$TART_HOME/vms/$base" ]] || fail "There is no prepared image. See docs/virtual-mac.md."
    choose_run
    url="https://github.com/$repository/actions/runs/$run/attempts/$attempt"
    say "Run $run checks commit ${commit:0:9} of $branch, which the owner pushed: $url"
    look_at_network

    say "Copying the image, and starting it without a window"
    make_copy "$run" "$base"
    start_closed

    # Again, because something else could wait by now.
    expected="$run $attempt $waiting_job $branch $commit"
    choose_run
    [[ "$run $attempt $waiting_job $branch $commit" == "$expected" ]] || fail "Another run waits now. Start again."
    # And because this Mac could be in another network by now, or in a VPN.
    still_closed
    say "Registering a runner for one job"
    # Before the question, so that also a registration without an answer is found again.
    note "$repository"
    # Only variables and pipes have the answer, because every program can read the arguments of another one. bash must
    # not show it either, whatever was turned on before.
    { set +xv; } 2> /dev/null
    # Every repository has the group 1.
    response="$(jq -n --arg name "$copy" --arg label "$label" '{name: $name, runner_group_id: 1, labels: [$label], work_folder: "_work"}' |
        limited "$answer_limit" gh api -X POST "repos/$repository/actions/runners/generate-jitconfig" --input -)" || fail "GitHub did not register the runner."
    number="$(printf '%s' "$response" | jq -r .runner.id)" || number=""
    [[ "$number" =~ ^[0-9]+$ ]] || fail "GitHub gave the runner no number."
    note "$repository $number"
    config="$(printf '%s' "$response" | jq -r .encoded_jit_config)" || config=""
    [[ "$config" =~ ^[A-Za-z0-9+/=]+$ && "$config" != null ]] || fail "GitHub gave no registration."
    # The limit here is only the last resort. The two below count from the moments that they are for.
    { wrap=exec inside $((pickup_limit + job_limit + 2 * answer_limit)) run "$repository" "$run" "$attempt" check "$commit" "$branch" "$retry"; } \
        < <(printf '%s\n' "$config") 9>&- &
    job=$!
    unset response config

    started=$SECONDS
    while alive "$job"; do
        nap "$pause"
        still_watched
        if ! alive "$guest" && alive "$job"; then fail "The virtual Mac stopped before the check ended."; fi
        if [[ $picked == yes ]]; then
            ((SECONDS - started < job_limit)) || fail "The job took longer than VIRTUAL_MAC_JOB_LIMIT, so it was stopped."
            continue
        fi
        # A question without an answer is asked again.
        state="$(api "repos/$repository/actions/jobs/$waiting_job" --jq '"\(.status) \(.runner_name)"' 2> /dev/null)" || state=""
        if [[ "$state" == "in_progress $copy" || "$state" == "completed $copy" ]]; then
            picked=yes
            started=$SECONDS
            say "The check runs in the virtual Mac"
        elif ((SECONDS - started >= pickup_limit)); then
            fail "GitHub did not give the job to the virtual Mac in time."
        fi
    done
    wait "$job" || status=$?
    job=""
    # Before the copy is deleted, with everything that the job wrote. Nothing waits for it, because the drive could hang.
    {
        exec 9>&-
        free="$(read_space)" || free=""
        if [[ -n "$free" ]]; then say "The drive has $free GiB free at the end of the job"; else say "The free space at the end of the job is unknown"; fi
    } &
    [[ $status != 3 ]] || fail "GitHub gave the virtual Mac another job, which it refused. Look at the runs on GitHub, and cancel what should not be there."
    [[ $status == 0 ]] || problem="The runner here ended with status $status. "
    alive "$guest" || problem+="The virtual Mac stopped by itself. "

    started=$SECONDS
    while :; do
        result="$(api "repos/$repository/actions/jobs/$waiting_job" --jq '"\(.status) \(.conclusion) \(.runner_name)"' 2> /dev/null)" || result=""
        [[ "$result" != "completed "* ]] || break
        ((SECONDS - started < result_limit)) || fail "GitHub shows no result. $problem$url"
        nap "$pause"
        still_watched
    done
    still_watched
    [[ "$result" == *" $copy" ]] || fail "Another machine did this check, not the virtual Mac. $problem$url"
    [[ "$result" == "completed success $copy" ]] || fail "The check did not pass: $(cut -d ' ' -f 2 <<< "$result"). $problem$url"
    [[ -z "$problem" ]] || fail "GitHub says that the check passed, but something went wrong here. $problem$url"
    echo "The check passed: $url"
}

open_folder
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
# Also without Softnet, which only a virtual Mac with a network needs.
leftovers
case "$command" in
    check | check-app) check_softnet; enough_space; check ;;
    prepare) enough_space; prepare ;;
    prepare-app) check_softnet; enough_space; prepare_app ;;
esac
