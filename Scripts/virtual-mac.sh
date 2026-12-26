#!/bin/bash
# Runs the waiting check of GitHub in a virtual Mac without a window, and deletes that Mac. See docs/virtual-mac.md.
# Usage: virtual-mac.sh check     does the one waiting check of a push to ospark
#        virtual-mac.sh prepare   makes the prepared image from the downloaded one, once
#        virtual-mac.sh clean     only removes what a crashed run left. `check` and `prepare` do that first, too
#
# Times are like 30s, 5m or 1h.
# VIRTUAL_MAC_FOLDER         Everything is in it, and nothing outside is deleted. It must be named OmniSpaceWM-virtual-macs.
#                            Default: /Volumes/RazerStore/OmniSpaceWM-virtual-macs
# VIRTUAL_MAC_REPOSITORY     Default: tgoeke/OmniSpaceWM
# VIRTUAL_MAC_LABEL          The value of the repository variable CHECK_RUNNER. Default: ospark-virtual-mac
# VIRTUAL_MAC_SOFTNET        The program that closes the network. Default: /usr/local/libexec/omnispacewm/softnet
# VIRTUAL_MAC_BLOCK          More addresses to block, as a comma-separated list like 203.0.113.7/32. Default: none
# VIRTUAL_MAC_FREE_SPACE     In GiB. With less, nothing starts. Default: 200
# VIRTUAL_MAC_ANSWER_LIMIT   For each answer of GitHub or Tart. Default: 1m
# VIRTUAL_MAC_COPY_LIMIT     For copying the image. Default: 5m
# VIRTUAL_MAC_START_LIMIT    Until the virtual Mac answers. Default: 5m
# VIRTUAL_MAC_NETWORK_LIMIT  Until it reaches the internet. Default: 1m
# VIRTUAL_MAC_WEB_LIMIT      For one question to the internet in that time. Default: 10s
# VIRTUAL_MAC_PROBE_LIMIT    For each try to reach this Mac or the router from inside. Default: 3s
# VIRTUAL_MAC_PORTS          The ports that are tried there, besides a ping. Default: 22 80 443 445 5900
# VIRTUAL_MAC_PUBLIC         An address on the internet that answers a ping. Default: 1.1.1.1
# VIRTUAL_MAC_PICKUP_LIMIT   Until GitHub gives it the job. Default: 5m
# VIRTUAL_MAC_JOB_LIMIT      For the job, which has a limit of its own in check.yml. Default: 40m
# VIRTUAL_MAC_RESULT_LIMIT   Until GitHub shows the result. Default: 2m
# VIRTUAL_MAC_STOP_LIMIT     For shutting down, before it is switched off. Default: 30s
# VIRTUAL_MAC_PAUSE          Between two questions. Default: 5s
# VIRTUAL_MAC_REMOVE_TRIES, VIRTUAL_MAC_REMOVE_PAUSE   How often to try to remove the registration, and the time between.
#                            Default: 20, 15s
# Only for `prepare`:
# VIRTUAL_MAC_SOURCE         The downloaded image. Default: ghcr.io/cirruslabs/macos-golden-gate-xcode:27.3
# VIRTUAL_MAC_DIGEST         What the downloaded image must be, because its makers can change what the name means.
#                            Default: see below
# VIRTUAL_MAC_CPUS, VIRTUAL_MAC_MEMORY   Processors, and memory in MiB. Default: 6, 16384
# VIRTUAL_MAC_DNS            Name servers on the internet, because it may not ask this Mac. Default: 1.1.1.1 9.9.9.9
# VIRTUAL_MAC_RUNNER, VIRTUAL_MAC_RUNNER_CHECKSUM   Version and SHA-256 of GitHub's runner. Default: see below
# VIRTUAL_MAC_PART           In MB. The runner is sent in such parts, because the channel of Tart breaks if it gets 87 MB at
#                            once. Default: 10
# VIRTUAL_MAC_PREPARE_LIMIT  For the changes inside. Default: 10m
set -euo pipefail
umask 077
scripts="$(cd "$(dirname "$0")" && pwd)"
folder="${VIRTUAL_MAC_FOLDER:-/Volumes/RazerStore/OmniSpaceWM-virtual-macs}"
repository="${VIRTUAL_MAC_REPOSITORY:-tgoeke/OmniSpaceWM}"
label="${VIRTUAL_MAC_LABEL:-ospark-virtual-mac}"
softnet="${VIRTUAL_MAC_SOFTNET:-/usr/local/libexec/omnispacewm/softnet}"
# The program in the archive of Softnet 0.26.0. Another version needs another checksum here.
softnet_checksum=2ea5572268f814317bc3944d1352032f1f4dafe00bfe453eefc64e9dc32627a3
runner_version="${VIRTUAL_MAC_RUNNER:-2.339.1}"
runner_checksum="${VIRTUAL_MAC_RUNNER_CHECKSUM:-7858ee3f0b31047857e4d2a5ab1858ac57dc585152033cc3c806434376826962}"
source_image="${VIRTUAL_MAC_SOURCE:-ghcr.io/cirruslabs/macos-golden-gate-xcode:27.3}"
source_digest="${VIRTUAL_MAC_DIGEST:-sha256:94b7a957fc748b3e0a8c70a13f51bd81500cd7114b08669525b50446275fc896}"
base=ospark-base
branch=ospark
# Only a copy with such a name is ever deleted: the number of the run, or 0 while preparing, and a random part.
pattern='^ospark-check-([0-9]+)-[0-9a-f]{8}$'
copies="$folder/copies"
tart="$folder/tools/tart.app/Contents/MacOS/tart"
export TART_HOME="$folder/tart"
# Tart would otherwise delete images by itself when space is short.
export TART_NO_AUTO_PRUNE=1
copy="" guest="" job="" before=()

fail() {
    echo "FAILED: $1" >&2
    exit 1
}
say() { echo "- $1"; }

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
job_limit="$(seconds JOB_LIMIT 40m)"
result_limit="$(seconds RESULT_LIMIT 2m)"
stop_limit="$(seconds STOP_LIMIT 30s)"
prepare_limit="$(seconds PREPARE_LIMIT 10m)"
pause="$(seconds PAUSE 5s)"
remove_tries="$(number REMOVE_TRIES 20)"
remove_pause="$(seconds REMOVE_PAUSE 15s)"
free_space="$(number FREE_SPACE 200)"
cpus="$(number CPUS 6)"
memory="$(number MEMORY 16384)"
part_size="$(($(number PART 10) * 1000000))"
read -r -a ports <<< "${VIRTUAL_MAC_PORTS:-22 80 443 445 5900}"
[[ ${#ports[@]} -gt 0 && "${ports[*]}" =~ ^[0-9\ ]+$ ]] || fail "VIRTUAL_MAC_PORTS must be numbers, not ${ports[*]:-empty}."
public="${VIRTUAL_MAC_PUBLIC:-1.1.1.1}"
[[ "$public" =~ ^[0-9.]+$ ]] || fail "VIRTUAL_MAC_PUBLIC must be an address, not $public."
[[ "$repository" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || fail "VIRTUAL_MAC_REPOSITORY must be like owner/name."
# Capital letters would not match below, and a label of GitHub's own Macs must never lead here.
[[ "$label" =~ ^[a-z0-9-]*virtual-mac$ ]] || fail "VIRTUAL_MAC_LABEL must be in small letters and end with virtual-mac."

# Descriptor 9 is the lock. No program that could outlive this script may keep it.
limited() { perl -e 'alarm shift; exec @ARGV' "$@" 9>&-; }
api() { limited "$answer_limit" gh api "$@" < /dev/null; }
# In the background, because a signal waits for a program in the foreground.
nap() {
    sleep "$1" 9>&- &
    wait $! || true
}
alive() { [[ -n "$1" ]] && kill -0 "$1" 2> /dev/null; }

# The folder must be the right one, because things in it are deleted. A link could lead to another place.
open_folder() {
    [[ "$folder" == /*/OmniSpaceWM-virtual-macs ]] || fail "VIRTUAL_MAC_FOLDER must be a full path that ends with OmniSpaceWM-virtual-macs."
    [[ -d "$folder" ]] || fail "$folder is missing. Is the drive connected? To check on GitHub's Macs again, remove the variable CHECK_RUNNER of the repository."
    local part
    for part in "$folder" "$copies" "$TART_HOME" "$TART_HOME/vms" "$folder/lock"; do
        [[ ! -L "$part" ]] || fail "$part is a link, so nothing was changed."
    done
    [[ -x "$tart" ]] || fail "Tart is missing: $tart"
    mkdir -p "$copies"
    # macOS releases the lock when this script ends, also after a crash.
    exec 9>> "$folder/lock"
    /usr/bin/lockf -s -t 0 9 || fail "Another run uses the virtual Mac now. Nothing was changed."
}

enough_space() {
    local free
    free="$(/bin/df -g "$folder" | awk 'NR == 2 { print $4 }')"
    [[ "$free" =~ ^[0-9]+$ ]] || fail "The free space of the drive could not be read."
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
    [[ -u "$softnet" && -x "$softnet" ]] || fail "Softnet does not have its rights, so nothing was started. See docs/virtual-mac.md."
    [[ "$(shasum -a 256 < "$softnet" | cut -d ' ' -f 1)" == "$softnet_checksum" ]] || fail "$softnet is not the version that was checked, so it is not used."
}

# --- What is left of a run, and only of a run ---

# A copy is ours if its name fits, and this script wrote it down before making it.
ours() { [[ "$1" =~ $pattern && -d "$copies/$1" && ! -L "$copies/$1" ]]; }

delete_copy() {
    local name="$1" place="$TART_HOME/vms/$1"
    ours "$name" || { echo "FAILED: $name was not made here, so it is not deleted." >&2; return 1; }
    [[ ! -L "$place" ]] || { echo "FAILED: $place is a link, so it is not deleted." >&2; return 1; }
    [[ -e "$place" ]] || return 0
    # Fails if it does not run any more.
    limited $((stop_limit + answer_limit)) "$tart" stop "$name" --timeout "$stop_limit" > /dev/null 2>&1 < /dev/null || true
    limited "$answer_limit" "$tart" delete "$name" < /dev/null || true
    [[ ! -e "$place" ]] || { echo "FAILED: the virtual Mac $name could not be deleted." >&2; return 1; }
    say "The virtual Mac $name is deleted"
}

# GitHub removes the runner itself after its job. It keeps one that was stopped halfway until the run is cancelled.
remove_runner() {
    local name="$1" run try id has_job
    [[ "$name" =~ $pattern ]] || return 1
    run="${BASH_REMATCH[1]}"
    for ((try = 1; try <= remove_tries; try++)); do
        if id="$(api --paginate "repos/$repository/actions/runners?per_page=100" --jq ".runners[] | select(.name == \"$name\") | .id")"; then
            [[ -n "$id" ]] || { say "The runner $name is not registered any more"; return 0; }
            # Only if this runner has the job. A run that still waits stays as it is.
            has_job="$(api --paginate "repos/$repository/actions/runs/$run/jobs?per_page=100" \
                --jq ".jobs[] | select(.status == \"in_progress\" and .runner_name == \"$name\") | .id")" || has_job=""
            if [[ -n "$has_job" && $try == 1 ]]; then
                say "Cancelling the run on GitHub"
                api -X POST "repos/$repository/actions/runs/$run/cancel" > /dev/null || true
            elif [[ -n "$has_job" ]]; then
                # This way does not wait for an answer of the runner, which is gone.
                api -X POST "repos/$repository/actions/runs/$run/force-cancel" > /dev/null 2>&1 || true
            fi
            if [[ "$id" =~ ^[0-9]+$ ]] && api -X DELETE "repos/$repository/actions/runners/$id" > /dev/null 2>&1; then
                say "The registration of $name is removed"
                return 0
            fi
        fi
        ((try == remove_tries)) || nap "$remove_pause"
    done
    echo "FAILED: the runner $name could not be removed. The next start tries it again. By hand: Settings, Actions, Runners." >&2
    return 1
}

# Everything of one copy. What could not be removed stays written down for the next start.
remove() {
    local name="$1" status=0
    delete_copy "$name" || status=1
    [[ ! -e "$copies/$name/registered" ]] || remove_runner "$name" || status=1
    [[ $status == 0 ]] || return 1
    rm -f "${copies:?}/${name:?}/registered" "${copies:?}/${name:?}/tart.log"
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
    if [[ -n "$copy" ]]; then
        [[ -z "$job" ]] || kill "$job" 2> /dev/null
        remove "$copy" || status=1
        ! alive "$guest" || kill -9 "$guest" 2> /dev/null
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
    limited "$copy_limit" "$tart" clone "$2" "$copy" < /dev/null || fail "The image could not be copied."
}

# Usage: start_copy OPTIONS OF TART   Starts it with the words in `before`. No window, sound or clipboard, and never a
# shared folder.
start_copy() {
    "${before[@]}" "$tart" run "$copy" --no-graphics --no-audio --no-clipboard --no-usb-accessories "$@" \
        < /dev/null > "$copies/$copy/tart.log" 2>&1 9>&- &
    guest=$!
    local started=$SECONDS
    # Through a channel of Tart that needs no network.
    until limited "$answer_limit" "$tart" exec "$copy" /usr/bin/true < /dev/null > /dev/null 2>&1; do
        alive "$guest" || { cat "$copies/$copy/tart.log" >&2; fail "The virtual Mac did not start."; }
        ((SECONDS - started < start_limit)) || fail "The virtual Mac did not answer in time."
        nap "$pause"
    done
    limited "$answer_limit" "$tart" exec -i "$copy" /bin/bash -c 'cat > "$HOME/virtual-mac-guest.sh"' < "$scripts/virtual-mac-guest.sh" ||
        fail "The virtual Mac did not take the script."
}
# Usage: inside LIMIT COMMAND ARGUMENTS   Runs a command of virtual-mac-guest.sh there. Never give a secret as an argument.
inside() {
    local limit="$1"
    shift
    limited "$limit" "$tart" exec -i "$copy" /bin/bash -c 'exec /bin/bash "$HOME/virtual-mac-guest.sh" "$@"' guest "$@"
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

# Sets run, waiting_job and commit to those of the one waiting check, or stops.
choose_run() {
    local waiting facts wrong place
    waiting="$(waiting_jobs)"
    [[ -n "$waiting" ]] || fail "No check waits for this virtual Mac. Is the variable CHECK_RUNNER of the repository $label? It counts only for runs that start later."
    [[ "$waiting" != *$'\n'* ]] || fail "More than one job could take this runner, so nothing was started. Cancel all but one on GitHub, in the runs: $(cut -d ' ' -f 1 <<< "$waiting" | sort -u | xargs)"
    read -r run waiting_job <<< "$waiting"
    facts="$(api "repos/$repository/actions/runs/$run")" || fail "GitHub did not describe run $run."
    wrong="$(jq -r --arg repository "$repository" --arg branch "$branch" '
        if .event != "push" then "it was not started by a push"
        elif (.path | split("@")[0]) != ".github/workflows/check.yml" then "it is another workflow"
        elif .repository.full_name != $repository or .head_repository.full_name != $repository then "it comes from another repository"
        elif .head_branch != $branch then "it is for another branch"
        elif .actor.login != .repository.owner.login or .triggering_actor.login != .repository.owner.login then "it was not started by the owner"
        else "nothing" end' <<< "$facts")" || fail "The description of run $run could not be read."
    [[ "$wrong" == nothing ]] || fail "Run $run is refused: $wrong. No virtual Mac gets it."
    commit="$(jq -r .head_sha <<< "$facts")"
    [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || fail "Run $run has no commit."
    place="$(api "repos/$repository/compare/$branch...$commit" --jq .status)" || fail "GitHub did not confirm that commit ${commit:0:9} is on the branch $branch."
    [[ "$place" == identical || "$place" == behind ]] || fail "Run $run is refused: commit ${commit:0:9} is not on the branch $branch."
}

# --- The commands ---

prepare() {
    local archive="$folder/download/actions-runner-osx-arm64-$runner_version.tar.gz" dns started image size sent said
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
        limited "$prepare_limit" curl -fsSL -o "$archive.part" \
            "https://github.com/actions/runner/releases/download/v$runner_version/${archive##*/}" || fail "The runner could not be downloaded."
        mv "$archive.part" "$archive"
    fi
    [[ "$(shasum -a 256 < "$archive" | cut -d ' ' -f 1)" == "$runner_checksum" ]] || fail "The runner has another checksum, so it is not used: $archive"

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
    # The end of the channel is no fault here. What it said is shown if the virtual Mac goes on.
    said="$(inside "$answer_limit" shutdown < /dev/null 2>&1)" || true
    started=$SECONDS
    while alive "$guest"; do
        ((SECONDS - started < start_limit)) || fail "The virtual Mac did not shut down in time: $said"
        nap "$pause"
    done
    # One that crashed while it shut down must not become the image.
    wait "$guest" || fail "The virtual Mac did not end as it should: $?. The image was not made."
    limited "$answer_limit" "$tart" rename "$copy" "$base" < /dev/null || fail "The prepared image could not get its name."
    # Nothing has the name of the copy any more. This removes its note.
    remove "$copy"
    copy=""
    echo "The prepared image is ready: $base"
}

check() {
    local blocked router own expected config response started picked=no state result url problem=""
    [[ -d "$TART_HOME/vms/$base" ]] || fail "There is no prepared image. See docs/virtual-mac.md."
    choose_run
    url="https://github.com/$repository/actions/runs/$run"
    say "Run $run checks commit ${commit:0:9}, which the owner pushed: $url"
    # Only to try them from inside. They are never printed.
    router="$(/sbin/route -n get default | awk '$1 == "gateway:" { print $2 }')"
    own="$(/usr/sbin/ipconfig getifaddr "$(/sbin/route -n get default | awk '$1 == "interface:" { print $2 }')")" || own=""
    [[ "$router" =~ ^[0-9.]+$ && "$own" =~ ^[0-9.]+$ ]] || fail "The addresses of this Mac and its router could not be read, so the closed network could not be tried."

    say "Copying the image, and starting it without a window"
    make_copy "$run" "$base"
    # Without these, Softnet lets only the internet through, and this Mac. The list names everything at home, and this Mac.
    blocked=@host,0.0.0.0/8,10.0.0.0/8,100.64.0.0/10,127.0.0.0/8,169.254.0.0/16,172.16.0.0/12,192.168.0.0/16,224.0.0.0/3
    [[ -z "${VIRTUAL_MAC_BLOCK:-}" ]] || blocked+=",$VIRTUAL_MAC_BLOCK"
    # Tart looks for softnet on PATH.
    before=(env "PATH=$(dirname "$softnet"):/usr/bin:/bin:/usr/sbin:/sbin")
    start_copy --net-softnet "--net-softnet-block=$blocked"
    # This Mac's address there, its other one, and the router: each with a ping and every port. Two more tries go to the internet.
    inside $((network_limit + answer_limit + (3 * (1 + ${#ports[@]}) + 2) * probe_limit)) \
        closed "$network_limit" "$web_limit" "$probe_limit" "${ports[*]}" "$public" "$router" "$own" < /dev/null ||
        fail "The network of the virtual Mac is not as it should be, so it gets no job."

    # Again, because something else could wait by now.
    expected="$run $waiting_job $commit"
    choose_run
    [[ "$run $waiting_job $commit" == "$expected" ]] || fail "Another run waits now. Start again."
    say "Registering a runner for one job"
    # Before the question, so that also a registration without an answer is found again.
    touch "$copies/$copy/registered"
    # Only variables and pipes have the answer, because every program can read the arguments of another one.
    # Every repository has the group 1.
    response="$(jq -n --arg name "$copy" --arg label "$label" '{name: $name, runner_group_id: 1, labels: [$label], work_folder: "_work"}' |
        limited "$answer_limit" gh api -X POST "repos/$repository/actions/runners/generate-jitconfig" --input -)" || fail "GitHub did not register the runner."
    config="$(printf '%s' "$response" | jq -r .encoded_jit_config)" || config=""
    [[ "$config" =~ ^[A-Za-z0-9+/=]+$ && "$config" != null ]] || fail "GitHub gave no registration."
    printf '%s\n' "$config" | inside $((pickup_limit + job_limit)) run "$repository" "$run" "$commit" "$branch" 9>&- &
    job=$!
    unset response config

    started=$SECONDS
    while alive "$job"; do
        nap "$pause"
        alive "$guest" || fail "The virtual Mac stopped before the check ended."
        [[ $picked == no ]] || continue
        # A question without an answer is asked again.
        state="$(api "repos/$repository/actions/jobs/$waiting_job" --jq '"\(.status) \(.runner_name)"' 2> /dev/null)" || state=""
        if [[ "$state" == "in_progress $copy" || "$state" == "completed $copy" ]]; then
            picked=yes
            say "The check runs in the virtual Mac"
        elif ((SECONDS - started >= pickup_limit)); then
            fail "GitHub did not give the job to the virtual Mac in time."
        fi
    done
    wait "$job" || problem="The runner ended with status $?. "
    job=""

    started=$SECONDS
    while :; do
        result="$(api "repos/$repository/actions/jobs/$waiting_job" --jq '"\(.status) \(.conclusion) \(.runner_name)"' 2> /dev/null)" || result=""
        [[ "$result" != "completed "* ]] || break
        ((SECONDS - started < result_limit)) || fail "GitHub shows no result. $problem$url"
        nap "$pause"
    done
    [[ "$result" == "completed success $copy" ]] || fail "The check did not pass: $(cut -d ' ' -f 2 <<< "$result"). $problem$url"
    echo "The check passed: $url"
}

command="${1:-}"
[[ $# == 1 && "$command" =~ ^(check|prepare|clean)$ ]] || fail "Usage: virtual-mac.sh check|prepare|clean"
open_folder
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
# Also without Softnet, which only a check needs.
leftovers
[[ "$command" != check ]] || check_softnet
[[ "$command" == clean ]] || { enough_space; "$command"; }
