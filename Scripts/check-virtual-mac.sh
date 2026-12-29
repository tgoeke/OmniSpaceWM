#!/bin/bash
# Tries virtual-mac.sh with stand-ins for GitHub, Tart and Softnet, in a throwaway folder.
# No virtual Mac, no network, and nothing of this Mac changes. Only a real run shows what the real ones do.
set -euo pipefail
cd "$(dirname "$0")/.."
# In two steps: `cd ""` stays here and counts as done, so without a temporary folder, the line with trap would delete this one.
folder="$(mktemp -d)"
folder="$(cd "${folder:?}" && pwd -P)"
trap 'rm -rf "${folder:?}"' EXIT
export FAKE="$folder/fake" VIRTUAL_MAC_FOLDER="$folder/drive/OmniSpaceWM-virtual-macs" VIRTUAL_MAC_SOFTNET="$folder/rights/softnet"
export VIRTUAL_MAC_REPOSITORY=owner/tools VIRTUAL_MAC_FREE_SPACE=1 VIRTUAL_MAC_PAUSE=1s VIRTUAL_MAC_REMOVE_PAUSE=1s \
    VIRTUAL_MAC_REMOVE_TRIES=3 VIRTUAL_MAC_PICKUP_LIMIT=20s VIRTUAL_MAC_START_LIMIT=20s VIRTUAL_MAC_ANSWER_LIMIT=20s \
    VIRTUAL_MAC_DELETE_LIMIT=5s
# The developer could have set these.
unset VIRTUAL_MAC_LABEL VIRTUAL_MAC_BLOCK VIRTUAL_MAC_SOURCE VIRTUAL_MAC_CPUS VIRTUAL_MAC_MEMORY VIRTUAL_MAC_DNS VIRTUAL_MAC_RUNNER \
    VIRTUAL_MAC_WEB_LIMIT VIRTUAL_MAC_PROBE_LIMIT VIRTUAL_MAC_PORTS VIRTUAL_MAC_PUBLIC VIRTUAL_MAC_DIGEST VIRTUAL_MAC_COPY_LIMIT VIRTUAL_MAC_JOB_LIMIT VIRTUAL_MAC_RESULT_LIMIT VIRTUAL_MAC_NETWORK_LIMIT VIRTUAL_MAC_STOP_LIMIT VIRTUAL_MAC_PREPARE_LIMIT VIRTUAL_MAC_PART \
    VIRTUAL_MAC_RETRY VIRTUAL_MAC_ABSENT_TRIES VIRTUAL_MAC_DISPLAY VIRTUAL_MAC_APP_BRANCH VIRTUAL_MAC_APP_PREPARE_LIMIT \
    VIRTUAL_MAC_LIX VIRTUAL_MAC_LIX_CHECKSUM VIRTUAL_MAC_LIX_INSTALLER_CHECKSUM VIRTUAL_MAC_SOUND VIRTUAL_MAC_SOUND_CHECKSUM \
    VIRTUAL_MAC_SOUND_LIMIT
drive="$VIRTUAL_MAC_FOLDER"
vms="$drive/tart/vms"

fail() {
    echo "FAILED: $1" >&2
    [[ ! -s "$folder/output" ]] || sed 's/^/    /' "$folder/output" >&2
    exit 1
}

mkdir -p "$folder/bin" "$FAKE" "$folder/scripts" "$folder/rights" "$drive/tools/tart.app/Contents/MacOS" "$drive/download" "$vms/ospark-base" \
    "$folder/drive/of the owner" "$vms/of-the-owner"
echo "keep" | tee "$folder/drive/of the owner/file" "$vms/of-the-owner/disk" "$vms/ospark-base/disk" > /dev/null
# The secret of the registration, which may only go through a pipe.
export SECRET="c2VjcmV0LXJlZ2lzdHJhdGlvbg=="

cat > "$folder/bin/gh" <<'GH'
#!/bin/bash
set -euo pipefail
echo "gh $*" >> "$FAKE/calls"
[[ "$1" == api ]]
# The real one goes on after an alarm.
[[ ! -e "$FAKE/deaf" ]] || exec perl -e '$SIG{ALRM} = $SIG{TERM} = "IGNORE"; sleep 60'
[[ "$*" != *generate-jitconfig* || -z "${GH_DEBUG:-}${DEBUG:-}" ]] || echo "$SECRET" >&2
shift
method=GET filter=. url="" input=no
while [[ $# -gt 0 ]]; do
    case "$1" in
        -X) method="$2"; shift ;;
        --jq) filter="$2"; shift ;;
        --input) input=yes; shift ;;
        --paginate) ;;
        *) url="$1" ;;
    esac
    shift
done
change() { jq "$@" "$FAKE/github" > "$FAKE/github.new"; mv "$FAKE/github.new" "$FAKE/github"; }
base=repos/owner/tools
answer="$FAKE/answer.$$"
exec 3>&1
case "$method ${url%%\?*}" in
    "GET $base/actions/runs")
        # Another run can come while the virtual Mac starts.
        [[ ! -e "$FAKE/later" || ! -e "$FAKE/started" ]] || cp "$FAKE/later" "$FAKE/github"
        status="${url#*status=}"
        jq --arg status "${status%%&*}" '{workflow_runs: [.runs[] | select(.status == $status)]}' "$FAKE/github" ;;
    "GET $base/actions/runs/"*/jobs) run="${url%/jobs*}"; jq --argjson run "${run##*/}" '{jobs: [.jobs[] | select(.run_id == $run)]}' "$FAKE/github" ;;
    "GET $base/actions/runs/"*) jq --argjson run "${url##*/}" '.runs[] | select(.id == $run)' "$FAKE/github" ;;
    "GET $base/actions/jobs/"*)
        [[ ! -e "$FAKE/silent" || ! -e "$FAKE/ended" ]] || { touch "$FAKE/asking"; sleep 15; touch "$FAKE/answered"; }
        jq --argjson job "${url##*/}" '.jobs[] | select(.id == $job)' "$FAKE/github" ;;
    "GET $base/git/ref/heads/"*) jq -n --arg ref "${url#*/heads/}" '{object: {sha: (input | .[$ref] // error("Not Found"))}}' "$FAKE/tips" ;;
    "GET $base/activity") ref="${url#*ref=}"; jq --arg ref "${ref%%&*}" '[.[] | select(.ref == $ref)]' "$FAKE/activity" ;;
    # The tip of a branch, never its name, which a tag can have too.
    "GET $base/compare/$TIP..."*) jq -n --arg place "$(cat "$FAKE/place")" '{status: $place}' ;;
    "GET $base/actions/runners")
        # GitHub can still be making one that nobody got an answer for.
        if [[ -e "$FAKE/slow-runner" ]]; then
            echo >> "$FAKE/slow-runner"
            [[ "$(wc -l < "$FAKE/slow-runner")" -ne 2 ]] || change --slurpfile new "$FAKE/asked" '.runners += [{id: 23, name: $new[0].name}]'
        fi
        jq '{runners}' "$FAKE/github" ;;
    "GET $base/actions/runners/"*)
        [[ ! -e "$FAKE/no-word" ]] || exit 1
        # As the real one: the reason goes where the answer would be.
        jq -e --argjson id "${url##*/}" '.runners[] | select(.id == $id)' "$FAKE/github" ||
            { echo '{"message":"Not Found","status":"404"}' >&3; echo "gh: Not Found (HTTP 404)" >&2; exit 1; } ;;
    "POST $base/actions/runners/generate-jitconfig")
        [[ $input == yes ]]
        cat > "$FAKE/asked"
        [[ ! -e "$FAKE/slow-runner" ]] || exit 1
        change --slurpfile new "$FAKE/asked" '.runners += [{id: 23, name: $new[0].name}]'
        # The answer can get lost after GitHub made the runner.
        [[ ! -e "$FAKE/no-answer" ]] || exit 1
        jq -n '{runner: {id: 23}, encoded_jit_config: env.SECRET}' ;;
    "DELETE $base/actions/runners/23")
        cat "$VIRTUAL_MAC_FOLDER/copies/"*/registered > "$FAKE/note"
        [[ ! -e "$FAKE/stuck" ]] || exit 1
        # GitHub keeps a runner that has a job.
        jq -e '. as $all | any(.jobs[]; .status == "in_progress" and .runner_name == $all.runners[0].name) | not' "$FAKE/github" > /dev/null || { echo "HTTP 422" >&2; exit 1; }
        change '.runners = []'
        echo '{}' ;;
    "POST $base/actions/runs/"*/cancel | "POST $base/actions/runs/"*/force-cancel)
        # The first kind waits for the runner, which can be gone.
        [[ "$url" == */cancel && -e "$FAKE/slow-cancel" ]] || change '(.jobs[] | select(.status == "in_progress")) |= (.status = "completed" | .conclusion = "cancelled")'
        echo '{}' ;;
    *) echo "unexpected: $method $url" >&2; exit 1 ;;
esac > "$answer"
jq -r "$filter" "$answer"
GH

cat > "$drive/tools/tart.app/Contents/MacOS/tart" <<'TART'
#!/bin/bash
set -euo pipefail
echo "tart $*" >> "$FAKE/calls"
[[ "$TART_HOME" == "$VIRTUAL_MAC_FOLDER/tart" && "$TART_NO_AUTO_PRUNE" == 1 ]]
vms="$TART_HOME/vms"
command="$1"
shift
[[ "${1:-}" != -i ]] || shift
name="${1:-}"
# A virtual Mac runs while the program does whose number is in its file `running`.
runs() { kill -0 "$(cat "$vms/$name/running" 2> /dev/null || echo none)" 2> /dev/null; }
goes_on() { [[ -d "$vms/$name" && ! -e "$vms/$name/stopped" ]]; }
[[ ! -e "$FAKE/dumb" || "$command" != list ]] || exit 1
# As the real one, which clears its tmp at the start of every other command.
mkdir -p "$TART_HOME/tmp"
if [[ "$command" != clone && -e "$FAKE/undeletable" ]]; then
    # It goes on then.
    echo "Failed to perform garbage collection: the reason" >&2
elif [[ "$command" != clone ]]; then
    rm -rf "${TART_HOME:?}/tmp/half"
fi
change() { jq "$@" "$FAKE/github" > "$FAKE/github.new"; mv "$FAKE/github.new" "$FAKE/github"; }
case "$command" in
    list) jq -n --arg name "$(cat "$FAKE/downloaded" 2> /dev/null || true)" '[{Name: $name}]' ;;
    clone)
        [[ "$1" == ghcr.io/* || -d "$vms/$1" ]]
        [[ ! -e "$FAKE/stranded" ]] || { mkdir -p "$TART_HOME/tmp/half"; exit 1; }
        mkdir "$vms/$2"
        [[ ! -e "$FAKE/half-copy" ]] || exit 1
        [[ ! -e "$FAKE/slow-copy" ]] || sleep 3
        echo "copy" > "$vms/$2/disk" ;;
    fqn) echo "${1%:*}@$(cat "$FAKE/digest")" ;;
    set) ;;
    run)
        command -v softnet > "$FAKE/softnet" || true
        [[ ! -e "$FAKE/no-start" ]] || { echo "the reason of Tart"; exit 1; }
        echo $$ > "$vms/$name/running"
        touch "$FAKE/started"
        # Until it is stopped or deleted, but not forever.
        for ((i = 0; i < 600; i++)); do goes_on || exit "$(cat "$FAKE/ends" 2> /dev/null || echo 0)"; sleep 0.1; done ;;
    exec)
        shift
        runs
        [[ "$1" != /usr/bin/true ]] || { [[ ! -e "$FAKE/mute" ]]; exit; }
        if [[ "$3" == cat* ]]; then cat > "$vms/$name/script"; exit; fi
        [[ "$4" == guest ]]
        case "$5" in
            take) cat >> "$FAKE/received-runner" ;;
            prepare | prepare-app)
                touch "$FAKE/preparing"
                [[ ! -e "$FAKE/slow-prepare" ]] || while goes_on; do sleep 0.1; done
                echo "changed" >> "$vms/$name/disk"; exit "$(cat "$FAKE/prepares" 2> /dev/null || echo 0)" ;;
            shutdown) touch "$vms/$name/stopped" ;;
            closed)
                touch "$FAKE/trying"
                # What changes at home in the meantime.
                [[ ! -d "$FAKE/change" ]] || cp "$FAKE/change/"* "$FAKE/"
                [[ ! -e "$FAKE/slow-network" ]] || sleep 8
                printf 'it is \033[31mred\007\n'; [[ ! -e "$FAKE/open" ]] ;;
            run)
                IFS= read -r registration
                printf '%s' "$registration" > "$FAKE/received"
                printf 'it is \033[32mgreen\007\n'
                [[ ! -e "$FAKE/never" ]] || exec sleep 5
                by="$name"
                [[ ! -e "$FAKE/other-machine" ]] || by=somebody
                [[ ! -e "$FAKE/other-run" ]] || change --arg name "$name" '(.jobs[] | select(.run_id == 200)) |= (.status = "in_progress" | .runner_name = $name)'
                [[ ! -e "$FAKE/other-job" ]] || exit 3
                change --arg name "$by" --argjson run "$7" '(.jobs[] | select(.run_id == $run)) |= (.status = "in_progress" | .runner_name = $name)'
                touch "$FAKE/working"
                if [[ -e "$FAKE/hang" ]]; then
                    for ((i = 0; i < 600; i++)); do goes_on || exit 1; sleep 0.1; done
                    exit 1
                fi
                [[ ! -e "$FAKE/slow-result" ]] || { touch "$FAKE/ended"; exit 0; }
                # GitHub removes the runner after its job.
                change --arg end "$(cat "$FAKE/conclusion")" --argjson run "$7" '(.jobs[] | select(.run_id == $run)) |= (.status = "completed" | .conclusion = $end) | .runners = []'
                exit "$(cat "$FAKE/runner-ends" 2> /dev/null || echo 0)" ;;
        esac ;;
    stop) runs; [[ ! -e "$FAKE/stubborn" ]] || exit 1; touch "$vms/$name/stopped" ;;
    delete)
        ! runs || { echo "it runs" >&2; exit 1; }
        # The lock of Tart can be there for a moment longer.
        if [[ -e "$FAKE/locked" ]]; then
            echo >> "$FAKE/locked"
            [[ "$(wc -l < "$FAKE/locked")" -ge 3 ]] || { echo "it is locked" >&2; exit 1; }
        fi
        rm -rf "${vms:?}/${name:?}" ;;
    rename) mv "$vms/$1" "$vms/$2" ;;
    *) exit 1 ;;
esac
TART

# Everything belongs to root here, except for the path in this file. The rights of Softnet itself are asked in another way.
printf '#!/bin/bash\n[[ "$2" != *g* ]] || { cat "$FAKE/softnet-rights"; exit; }\n[[ "$3" != "$(cat "$FAKE/loose" 2> /dev/null)" ]] || { cat "$FAKE/loose-rights"; exit; }\necho "0 755"\n' > "$folder/bin/stat"
# This Mac is .7, and its router .1. Inside, it is the gateway, 192.168.64.1, and 192.0.2.9 is on the internet.
printf '#!/bin/bash\n[[ ! -e "$FAKE/way" ]] || exec cat "$FAKE/way"\nprintf "gateway: %%s\\ninterface: en0\\n" "$(cat "$FAKE/gateway" 2> /dev/null || echo 192.168.77.1)"\n' > "$folder/bin/route"
printf '#!/bin/bash\ncat "$FAKE/own" 2> /dev/null || echo 192.168.77.7\n' > "$folder/bin/ipconfig"
printf '#!/bin/bash\ncat "$FAKE/networks"\n' > "$folder/bin/ifconfig"
printf '#!/bin/bash\ncat "$FAKE/stealth"\n' > "$folder/bin/socketfilterfw"
printf '#!/bin/bash\n[[ "$*" == "-rn -f inet" ]] && cat "$FAKE/routes"\n' > "$folder/bin/netstat"
# Both answer only for what is in the list, as "ADDRESS PORT" or "ADDRESS ping", with the words and numbers of macOS.
printf '#!/bin/bash\ngrep -qx "${*: -1} ping" "$FAKE/answering" || exit 2\n' > "$folder/bin/ping"
cat > "$folder/bin/nc" <<'NC'
#!/bin/bash
address="${*: -2:1}" port="${*: -1}"
[[ "$address" != api.github.com ]] || exit "$(cat "$FAKE/nc-public" 2> /dev/null || echo 0)"
[[ ! -e "$FAKE/nc-fails" ]] || { echo "nc: something else" >&2; exit 1; }
if grep -qx "$address $port" "$FAKE/answering"; then echo "Connection to $address port $port [tcp/*] succeeded!" >&2; exit; fi
if grep -qx "$address $port refused" "$FAKE/answering"; then why="Connection refused"; else why="Operation timed out"; fi
[[ "${LC_ALL:-}" == C ]] || why="in another language"
echo "nc: connectx to $address port $port (tcp) failed: $why" >&2
exit 1
NC
cat > "$folder/bin/curl" <<'CURL'
#!/bin/bash
while [[ $# -gt 0 ]]; do [[ "$1" != -o ]] || to="$2"; shift; done
[[ ! -e "$FAKE/no-internet" ]] || exit 1
[[ "$to" == /dev/null ]] || cat "$FAKE/download" > "$to"
CURL
printf '#!/bin/bash\n[[ ! -e "$FAKE/no-df" || ! -e "$FAKE/working" ]] || exit 1\n[[ ! -e "$FAKE/slow-df" || ! -e "$FAKE/working" ]] || exec sleep 60\nexec /bin/df "$@"\n' > "$folder/bin/df"
chmod +x "$folder/bin/"* "$drive/tools/tart.app/Contents/MacOS/tart"
echo "stand-in" > "$VIRTUAL_MAC_SOFTNET"
chmod 4755 "$VIRTUAL_MAC_SOFTNET"
sum="$(shasum -a 256 < "$VIRTUAL_MAC_SOFTNET" | cut -d ' ' -f 1)"
programs='[^[:alnum:]]/bin/df |/usr/bin/(stat|nc) |/sbin/(route|ping) |/usr/sbin/(ipconfig|netstat) |/sbin/ifconfig |/usr/libexec/ApplicationFirewall/socketfilterfw '
sed -E -e "s#(/bin|/usr/bin|/usr/sbin|/sbin|/usr/libexec/ApplicationFirewall)/(df|stat|nc|route|ping|ipconfig|ifconfig|netstat|socketfilterfw) #$folder/bin/\\2 #g" \
    -e "s|^softnet_checksum=.*|softnet_checksum=$sum|" -e "s|^usual_repository=.*|usual_repository=owner/tools|" Scripts/virtual-mac.sh > "$folder/scripts/virtual-mac.sh"
! grep -v '^ *#' "$folder/scripts/virtual-mac.sh" | grep -E "$programs" || fail "not every stand-in is in its place"
grep -q "^softnet_checksum=$sum$" "$folder/scripts/virtual-mac.sh" || fail "it wants another Softnet"
cp Scripts/virtual-mac-guest.sh "$folder/scripts/"
chmod +x "$folder/scripts/"*
export PATH="$folder/bin:$PATH"
script="$folder/scripts/virtual-mac.sh"
commit=0123456789012345678901234567890123456789
# The newest commit of every branch of the tools, and of the app except dev.
export TIP=9876543210987654321098765432109876543210

# Usage: moved HOW WHO COMMIT [REF]   The last change of a branch, dev if no other one is named.
moved() {
    jq -n --arg how "$1" --arg who "$2" --arg commit "$3" --arg ref "${4:-refs/heads/dev}" \
        '[{ref: $ref, activity_type: $how, after: $commit, actor: {login: $who}}]' > "$FAKE/activity"
}
# A push by the owner that waits, and a release that waits for a Mac of GitHub.
reset() {
    rm -rf "${FAKE:?}"
    mkdir "$FAKE"
    jq -n --arg commit "$commit" '
        def run($id): {id: $id, run_attempt: 2, status: "queued", event: "push", path: ".github/workflows/check.yml", head_branch: "ospark", head_sha: $commit,
            repository: {full_name: "owner/tools", owner: {login: "owner"}}, head_repository: {full_name: "owner/tools"},
            actor: {login: "owner"}, triggering_actor: {login: "owner"}};
        def job($id; $run; $labels): {id: $id, run_id: $run, status: "queued", conclusion: null, runner_name: null, labels: $labels};
        {runs: [run(100), run(200)], jobs: [job(1001; 100; ["ospark-virtual-mac"]), job(2001; 200; ["xcode-27"])], runners: []}' > "$FAKE/github"
    echo "192.168.77.1 53" > "$FAKE/answering"
    echo "192.168.77.7 ping" >> "$FAKE/answering"
    echo "Firewall stealth mode is off" > "$FAKE/stealth"
    printf 'lo0: flags\n\tinet 127.0.0.1 netmask 0xff000000\nen0: flags\n\tinet 192.168.77.7 netmask 0xffffff00 broadcast 192.168.77.255\n' > "$FAKE/networks"
    # As netstat prints them: without zeros at the end, and without the size if it is the usual one. macOS made the one with W
    # from another route.
    cat > "$FAKE/routes" <<'ROUTES'
Routing tables

Internet:
Destination        Gateway            Flags               Netif Expire
default            192.168.77.1       UGScg                 en0
default            link#22            UCSIg           bridge100      !
10                 10.1.1.1           UGSc                utun4
127                127.0.0.1          UCS                   lo0
127.0.0.1          127.0.0.1          UH                    lo0
169.254            link#11            UCS                   en0      !
172.16/12          10.1.1.1           UGSc                utun4
192.168.77         link#11            UCS                   en0      !
192.168.77.1/32    link#11            UCS                   en0      !
203.0.113.9        192.168.77.1       UGHWIi                en0
224.0.0/4          link#11            UmCS                  en0      !
255.255.255.255/32 link#11            UCS                   en0      !
ROUTES
    echo "0:80 4750" > "$FAKE/softnet-rights"
    echo behind > "$FAKE/place"
    echo success > "$FAKE/conclusion"
    moved push owner "$commit"
    jq -n --arg commit "$commit" '{dev: $commit} + ([("ospark", "topic/1.2-check", "a%2Bb@c=d,e", "_release", "%2Bx") | {(.): env.TIP}] | add)' > "$FAKE/tips"
    : > "$FAKE/calls"
}
# Usage: change FILTER   Changes what GitHub knows.
change() { jq "$1" "$FAKE/github" > "$FAKE/github.new"; mv "$FAKE/github.new" "$FAKE/github"; }
kept() {
    [[ "$(cat "$folder/drive/of the owner/file" "$vms/of-the-owner/disk" "$vms/ospark-base/disk" 2>&1)" == $'keep\nkeep\nkeep' ]] || fail "$1: something else changed"
}
nothing_left() {
    [[ "$(ls "$vms" | xargs)" == "of-the-owner ospark-base" ]] || fail "$1: a virtual Mac is left: $(ls "$vms" | xargs)"
    [[ -z "$(ls -A "$drive/copies")" ]] || fail "$1: a note is left"
    [[ "$(jq '.runners | length' "$FAKE/github")" == 0 ]] || fail "$1: a runner is still registered"
    kept "$1"
}
# Usage: refuses TEXT [COMMAND]   Before anything is copied, deleted or registered.
refuses() {
    : > "$FAKE/calls"
    if "$script" "${2:-check}" > "$folder/output" 2>&1 < /dev/null; then fail "it went on, and should have said: $1"; fi
    grep -qF "$1" "$folder/output" || fail "it did not say: $1"
    ! grep -E "tart (clone|run|delete|rename)|-X " "$FAKE/calls" || fail "it did something before it refused: $1"
    kept "$1"
}

# Usage: start_until FILE [COMMAND]   In the background, until the stand-in made the file. perl turns Ctrl-C on again.
start_until() {
    perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' "$script" "${2:-check}" > "$folder/output" 2>&1 < /dev/null &
    running=$!
    for ((i = 0; i < 200; i++)); do [[ ! -e "$FAKE/$1" ]] || return 0; sleep 0.1; done
    fail "it did not get as far as: $1"
}

echo "- One waiting push of the owner gets one virtual Mac, which is deleted"
reset
"$script" check > "$folder/output" 2>&1 || fail "a good run failed"
nothing_left "passed"
# A later attempt has another address.
grep -q "The check passed: https://github.com/owner/tools/actions/runs/100/attempts/2$" "$folder/output" || fail "it does not name the attempt"
[[ "$(< "$FAKE/received")" == "$SECRET" ]] || fail "the registration did not arrive"
! grep -qF "$SECRET" "$FAKE/calls" "$folder/output" || fail "the registration was in a command or the output"
[[ "$(jq -c '[.labels, .runner_group_id, (.name | test("^ospark-check-100-[0-9a-f]{8}$"))]' "$FAKE/asked")" == '[["ospark-virtual-mac"],1,true]' ]] || fail "another runner: $(< "$FAKE/asked")"
[[ "$(grep -c generate-jitconfig "$FAKE/calls")" == 1 ]] || fail "more than one registration"
name="$(jq -r .name "$FAKE/asked")"
home=0.0.0.0/8,10.0.0.0/8,100.64.0.0/10,127.0.0.0/8,169.254.0.0/16,172.16.0.0/12,192.168.0.0/16,224.0.0.0/3
options="--no-graphics --no-audio --no-clipboard --no-usb-accessories"
[[ "$(grep "^tart run" "$FAKE/calls")" == "tart run $name $options --net-softnet --net-softnet-block=@host,$home" ]] ||
    fail "the virtual Mac started with other options: $(grep "^tart run" "$FAKE/calls")"
[[ "$(grep -c " guest closed 60 10 3 1 22 53 80 443 445 5900 1.1.1.1 192.168.77.1 192.168.77.7$" "$FAKE/calls")" == 1 ]] || fail "it tried something else from inside"
[[ "$(grep -c " guest run owner/tools 100 2 check $commit ospark 1$" "$FAKE/calls")" == 1 ]] || fail "it described another job"
[[ "$(< "$FAKE/softnet")" == "$VIRTUAL_MAC_SOFTNET" ]] || fail "Tart finds another Softnet: $(< "$FAKE/softnet")"
[[ "$(grep -n -m 1 " closed " "$FAKE/calls" | cut -d : -f 1)" -lt "$(grep -n -m 1 generate-jitconfig "$FAKE/calls" | cut -d : -f 1)" ]] || fail "it registered before the network was tried"
! grep -q "192\.168\." "$folder/output" || fail "it printed an address of the home network"
# What the inside says arrives, but no command for the terminal.
grep -q "it is \[31mred" "$folder/output" && grep -q "it is \[32mgreen" "$folder/output" || fail "it hides what the inside says"
! LC_ALL=C grep -q "[$(printf '\001-\010\013-\037\177')]" "$folder/output" || fail "a command for the terminal comes through"

# Whatever is turned on to look for a mistake, the registration stays out of it.
reset
GH_DEBUG=api DEBUG=api bash -x "$script" check > "$folder/output" 2>&1 || fail "a good run failed with tracing"
grep -q "^+* *choose_run" "$folder/output" || fail "nothing was traced"
[[ "$(< "$FAKE/received")" == "$SECRET" ]] || fail "the registration did not arrive with tracing"
! grep -qF "$SECRET" "$folder/output" || fail "tracing shows the registration"
# Without an answer about the drive, the result of the check still counts.
reset; touch "$FAKE/no-df"
"$script" check > "$folder/output" 2>&1 || fail "a good run failed because the drive did not answer"
grep -q "The free space at the end of the job is unknown" "$folder/output" || fail "it does not say that the drive did not answer"
reset; touch "$FAKE/slow-df"; started=$SECONDS
"$script" check > "$folder/output" 2>&1 || fail "a good run failed because the drive hangs"
((SECONDS - started < 15)) || fail "it waits for a drive that hangs"
nothing_left "a drive that hangs"
reset
VIRTUAL_MAC_BLOCK=203.0.113.7/32 "$script" check > "$folder/output" 2>&1 || fail "a good run failed with one more blocked address"
grep "^tart run" "$FAKE/calls" | grep -q -- "--net-softnet-block=@host,$home,203.0.113.7/32$" || fail "the additional address is not blocked"

echo "- A failure, a lost answer or a virtual Mac that does not start leaves nothing"
# Usage: fails TEXT
fails() {
    if "$script" check > "$folder/output" 2>&1 < /dev/null; then fail "it counts as passed: $1"; fi
    grep -qF "$1" "$folder/output" || fail "it did not say: $1"
    nothing_left "$1"
}
reset; echo failure > "$FAKE/conclusion"; fails "The check did not pass: failure"
reset; touch "$FAKE/no-answer"; fails "GitHub did not register the runner"
reset; touch "$FAKE/slow-runner"; fails "GitHub did not register the runner"
[[ "$(wc -l < "$FAKE/slow-runner")" -ge 2 && "$(grep -c "DELETE" "$FAKE/calls")" == 1 ]] || fail "it did not wait for a runner that came later"
reset; echo 1 > "$FAKE/runner-ends"; fails "GitHub says that the check passed, but something went wrong here. The runner here ended with status 1."
reset; touch "$FAKE/other-machine"; fails "Another machine did this check"
reset; touch "$FAKE/other-job"; fails "GitHub gave the virtual Mac another job, which it refused"
[[ "$(jq -r '.jobs[0].status' "$FAKE/github")" == queued ]] || fail "it cancelled a run that was not its own"
# GitHub keeps a runner until it noticed that the other job ended. That is remembered, and the job is not cancelled.
reset; touch "$FAKE/other-job" "$FAKE/other-run"
if "$script" check > "$folder/output" 2>&1; then fail "another job counts as passed"; fi
grep -q "could not be removed. The next start tries it again" "$folder/output" || fail "it hides that GitHub keeps the runner of another job"
! grep -q "/cancel\|/force-cancel" "$FAKE/calls" || fail "it cancelled a run that was not its own"
[[ "$(cat "$drive/copies/"*/registered)" == "owner/tools 23" ]] || fail "it forgets the runner of another job"
change '.jobs[1].status = "completed"'
"$script" clean > "$folder/output" 2>&1 || fail "the runner of another job stays"
nothing_left "another job"
reset; touch "$FAKE/hang"; VIRTUAL_MAC_JOB_LIMIT=2s fails "The job took longer than VIRTUAL_MAC_JOB_LIMIT"
reset; touch "$FAKE/locked"; echo failure > "$FAKE/conclusion"; fails "The check did not pass: failure"
[[ "$(grep -c "^tart delete" "$FAKE/calls")" == 3 ]] || fail "it did not try the deletion again"
# One that does not stop is ended, and only then deleted.
reset; touch "$FAKE/stubborn"; echo failure > "$FAKE/conclusion"; VIRTUAL_MAC_STOP_LIMIT=1s fails "The check did not pass: failure"
[[ "$(grep -c "^tart delete" "$FAKE/calls")" == 1 ]] || fail "it tried to delete one that still ran"
# gh goes on after an alarm, so the limit must end it.
reset; touch "$FAKE/deaf"; started=$SECONDS; VIRTUAL_MAC_ANSWER_LIMIT=1s fails "GitHub did not list the runs"
((SECONDS - started < 10)) || fail "the limit for an answer does not count"
reset; touch "$FAKE/half-copy"; fails "The image could not be copied"
reset; touch "$FAKE/stranded"; fails "The image could not be copied"
[[ ! -e "$drive/tart/tmp/half" ]] || fail "half of a copy still takes space"
# The next start clears it too, before it asks for the free space.
reset; touch "$FAKE/stranded" "$FAKE/dumb"
if "$script" check > "$folder/output" 2>&1; then fail "it copies nothing, and counts as passed"; fi
[[ -e "$drive/tart/tmp/half" ]] && grep -q "half of a copy could be left" "$folder/output" || fail "it hides that half of a copy is left"
mv "$FAKE/dumb" "$FAKE/undeletable"
if "$script" clean > "$folder/output" 2>&1; then fail "it goes on although half of a copy is left"; fi
grep -q "Tart says: Failed to perform garbage collection: the reason" "$folder/output" || fail "it does not say why half of a copy is left"
[[ -n "$(ls "$drive/copies")" ]] || fail "it forgets that half of a copy is left"
grep "^tart list" "$FAKE/calls" | grep -qv -- "--quiet" && fail "it looks into every disk"
mv "$FAKE/undeletable" "$FAKE/deletable"
if VIRTUAL_MAC_FREE_SPACE=999999999 "$script" check > "$folder/output" 2>&1; then fail "it starts without space"; fi
grep -q "GiB free" "$folder/output" || fail "it does not ask for the free space"
[[ ! -e "$drive/tart/tmp/half" ]] || fail "it asks for the free space before it clears half of a copy"
nothing_left "half of a copy"
# Stopping takes longer here than all the time for deleting.
reset; touch "$FAKE/stubborn" "$FAKE/locked"; echo failure > "$FAKE/conclusion"
VIRTUAL_MAC_STOP_LIMIT=4s VIRTUAL_MAC_DELETE_LIMIT=3s fails "The check did not pass: failure"
reset; touch "$FAKE/no-start"; fails "the reason of Tart"
reset; touch "$FAKE/never"; VIRTUAL_MAC_PICKUP_LIMIT=2s fails "did not give the job to the virtual Mac in time"
[[ "$(jq -r '.jobs[0].status' "$FAKE/github")" == queued ]] || fail "a run that nobody took was cancelled"
# Another machine could have taken it.
reset; touch "$FAKE/never" "$FAKE/started"; jq '.jobs[1] = .jobs[0] + {id: 1002, status: "in_progress", runner_name: "somebody"}' "$FAKE/github" > "$FAKE/github.new"; mv "$FAKE/github.new" "$FAKE/github"
VIRTUAL_MAC_PICKUP_LIMIT=2s fails "did not give the job to the virtual Mac in time"
! grep -q "/cancel" "$FAKE/calls" || fail "it cancelled the work of another machine"
reset; touch "$FAKE/open"; fails "The network of the virtual Mac is not as it should be"
! grep -q generate-jitconfig "$FAKE/calls" || fail "it registered with an open network"
reset; jq '.runs += [.runs[0] + {id: 300}] | .jobs += [.jobs[0] + {id: 3001, run_id: 300}]' "$FAKE/github" > "$FAKE/later"; fails "More than one job could take this runner"
! grep -q generate-jitconfig "$FAKE/calls" || fail "it registered although another run waits"
reset; jq '.runs[0].id = 300 | .jobs[0] += {id: 3001, run_id: 300}' "$FAKE/github" > "$FAKE/later"; fails "Another run waits now"
! grep -q generate-jitconfig "$FAKE/calls" || fail "it registered for another run than the one that it chose"
reset; jq '.runs[0].run_attempt = 3' "$FAKE/github" > "$FAKE/later"; fails "Another run waits now"
# This Mac gets into another network, or into a VPN, after the network was tried.
for change in "gateway 192.168.78.1" "own 192.168.77.8"; do
    reset; mkdir "$FAKE/change"; echo "${change#* }" > "$FAKE/change/${change% *}"
    fails "The way of this Mac to the internet changed"
    ! grep -q generate-jitconfig "$FAKE/calls" || fail "it registered in another network"
done
reset; mkdir "$FAKE/change"; { cat "$FAKE/routes"; echo "203.0.113 10.1.1.1 UGSc utun7"; } > "$FAKE/change/routes"
fails "that is not blocked, so it is stopped: utun7 (route)"
! grep -q generate-jitconfig "$FAKE/calls" || fail "it registered with a route that is not blocked"

# Or while the job runs. Without any network for a moment, nothing is open.
reset; touch "$FAKE/hang"; grep -v default "$FAKE/routes" > "$FAKE/no-routes"
start_until working; : > "$FAKE/way"; cp "$FAKE/no-routes" "$FAKE/routes"; sleep 3
kill -0 "$running" 2> /dev/null || fail "it stops when the network is gone for a moment"
echo "203.0.113 10.1.1.1 UGSc utun7" >> "$FAKE/routes"
if wait "$running"; then fail "a job goes on with a route that is not blocked"; fi
grep -q "could now reach a network of this Mac that is not blocked, so it is stopped: utun7 (route)" "$folder/output" || fail "it does not say why it stopped the job"
nothing_left "a new route during the job"
# Also if this Mac has no space for a temporary file. Then bash cannot pass a text to a program with <<<.
{
    sed -n -e '/^alive()/p' -e '/^still_closed() {/,/^}/p' Scripts/virtual-mac.sh
    cat <<'SHELL'
fail() { echo "FAILED: $1"; exit 1; }
way_out() { :; }
outside() { printf 'unknown\nutun7 (route)\n'; }
sleep 5 &
alive $! || echo "no program runs"
! alive 1 || echo "another program counts"
{ kill $!; wait $!; } 2> /dev/null
still_closed
SHELL
} > "$folder/no-space.sh"
said="$(ulimit -f 0; /bin/bash "$folder/no-space.sh" 2>&1)" || true
[[ "$said" == "FAILED: The virtual Mac could now reach"*": utun7 (route). Leave"* ]] || fail "without space for a temporary file, it misses a new route: $said"
# A VPN that takes all traffic has no other route than the one to the internet.
# The router of another network can have the same address.
for way in "interface: utun7" $'gateway: 10.1.1.1\ninterface: utun7' $'gateway: 192.168.77.1\ninterface: en7'; do
    reset; touch "$FAKE/hang"
    start_until working; echo "$way" > "$FAKE/way"
    if wait "$running"; then fail "a job goes on with another way to the internet"; fi
    grep -q "The way of this Mac to the internet changed while the virtual Mac worked" "$folder/output" || fail "it does not say that the way to the internet changed"
    nothing_left "another way to the internet"
done
# The virtual Mac still runs while GitHub has no result.
reset; touch "$FAKE/slow-result"
start_until ended
for ((i = 0; i < 200; i++)); do ! grep -q "at the end of the job" "$folder/output" || break; sleep 0.1; done
echo "203.0.113 10.1.1.1 UGSc utun7" >> "$FAKE/routes"
if wait "$running"; then fail "it waits for the result with a route that is not blocked"; fi
grep -q "so it is stopped: utun7 (route)" "$folder/output" || fail "it does not say why it stopped waiting for the result"
nothing_left "a new route before the result"
# Also while GitHub keeps it waiting for an answer, and if the reason cannot be written down, as on a full drive, or if the
# drive hangs. Whoever writes into a pipe that nobody reads waits forever.
mkfifo "$folder/hanging"
for drive_is in fine full hanging; do
    reset; touch "$FAKE/slow-result" "$FAKE/silent"
    start_until asking
    name="$(jq -r .name "$FAKE/asked")"
    guest="$(< "$vms/$name/running")"
    reason="is not watched any more, so the virtual Mac is stopped"
    case $drive_is in
        fine) reason="so it is stopped: utun7 (route)" ;;
        full) ln -s "$folder/none/opened" "$drive/copies/$name/opened" ;;
        hanging) ln -s "$folder/hanging" "$drive/copies/$name/opened" ;;
    esac
    echo "203.0.113 10.1.1.1 UGSc utun7" >> "$FAKE/routes"
    for ((i = 0; i < 100; i++)); do kill -0 "$guest" 2> /dev/null || break; sleep 0.1; done
    ! kill -0 "$guest" 2> /dev/null && [[ ! -e "$FAKE/answered" ]] || fail "it does not stop the virtual Mac before GitHub answers, and the drive is $drive_is"
    # Lets the one that writes end.
    [[ $drive_is != hanging ]] || perl -e 'alarm 10; open my $pipe, "<", $ARGV[0]; <$pipe>' "$folder/hanging"
    if wait "$running"; then fail "it counts as passed with a route that is not blocked"; fi
    grep -qF "$reason" "$folder/output" || fail "it does not say why it stopped while GitHub was silent"
    nothing_left "a new route while GitHub was silent"
done
# Also before the virtual Mac answers for the first time.
reset; touch "$FAKE/mute"
start_until started
echo "203.0.113 10.1.1.1 UGSc utun7" >> "$FAKE/routes"
if wait "$running"; then fail "it counts as passed with a route that came at the start"; fi
grep -q "so it is stopped: utun7 (route)" "$folder/output" || fail "it does not say why it stopped at the start"
nothing_left "a new route at the start"
# Nobody watches the network.
reset; touch "$FAKE/hang"
start_until working
pkill -KILL -P "$running" -f "virtual-mac.sh check$" || fail "nothing watches the network"
if wait "$running"; then fail "a job goes on although nobody watches the network"; fi
grep -q "is not watched any more, so the virtual Mac is stopped" "$folder/output" || fail "it does not say that nobody watches the network"
nothing_left "without the watch"

echo "- Only a push of the owner to a branch of ours gets in"
# Usage: refused CHANGE TEXT
refused() { reset; change "$1"; refuses "$2"; }
refused '.runs[0].event = "pull_request"' "it was not started by a push"
refused '.runs[0].event = "workflow_dispatch"' "it was not started by a push"
refused '.runs[0].path = ".github/workflows/other.yml"' "it is another workflow"
refused '.runs[0].head_repository.full_name = "stranger/tools"' "it comes from another repository"
refused '.runs[0].repository.full_name = "owner/other"' "it comes from another repository"
refused '.runs[0].head_repository = null' "it comes from another repository"
refused '.runs[0].actor.login = "stranger"' "it was not started by the owner"
refused '.runs[0].triggering_actor.login = "stranger"' "it was not started by the owner"
refused '.runs[0].head_sha = "short"' "has no commit"
refused '.jobs[0].labels = ["xcode-27"]' "No check waits for this virtual Mac"
refused '.jobs[0].status = "in_progress"' "No check waits for this virtual Mac"
for labels in '["ospark-virtual-mac"]' '["self-hosted"]' '["self-hosted", "macOS", "ARM64"]' '["OSPARK-virtual-mac"]' '[]'; do
    refused ".jobs[1].labels = $labels" "More than one job could take this runner"
done
# Also a second job in the same run, or in one that has started.
refused '.jobs[1] = .jobs[0] + {id: 1002}' "More than one job could take this runner"
refused '.runs[1].status = "in_progress" | .jobs[1].labels = ["ospark-virtual-mac"]' "More than one job could take this runner"
reset; echo diverged > "$FAKE/place"; refuses "is not on the branch ospark"
# The branch is gone. A tag with its name could still be there.
reset; echo '{}' > "$FAKE/tips"; refuses "GitHub does not know the branch ospark, or did not answer"
for name in topic/1.2-check a+b@c=d,e; do
    reset; change ".runs[0].head_branch = \"$name\""
    "$script" check > "$folder/output" 2>&1 || fail "a branch of the tools is refused: $name"
    grep -qF " guest run owner/tools 100 2 check $commit $name 1" "$FAKE/calls" || fail "it described another branch of the tools: $name"
    nothing_left "passed on $name"
done
reset; change '.runs[0].head_branch = "topic/1.2-check"'
echo diverged > "$FAKE/place"; refuses "is not on the branch topic/1.2-check"
refused '.runs[0].head_branch = "a b"' "the name of its branch has unusual characters"
refused '.runs[0].head_branch = null' "the name of its branch has unusual characters"
# One on ospark and one on another branch. The owner chooses, and the command cancels neither.
refused '.runs += [.runs[0] + {id: 300, head_branch: "topic/1.2-check"}] | .jobs += [.jobs[0] + {id: 3001, run_id: 300}]' \
    "Cancel all but one on GitHub, in the runs: 100 300"
[[ "$(jq -c '[.jobs[] | select(.run_id != 200).status]' "$FAKE/github")" == '["queued","queued"]' ]] || fail "it touched one of the two waiting checks"

echo "- Without a closed network, enough space, the drive or the image, nothing starts"
reset
VIRTUAL_MAC_SOFTNET="$folder/rights/none/softnet" refuses "Softnet is not installed"
for rights in "0:80 0750" "0:80 4755" "0:80 4770" "0:80 6750" "0:0 4750" "501:80 4750"; do
    echo "$rights" > "$FAKE/softnet-rights"; refuses "Softnet does not have its rights"
done
reset
chmod 644 "$VIRTUAL_MAC_SOFTNET"; refuses "Softnet does not have its rights"
echo "other" >> "$VIRTUAL_MAC_SOFTNET"; chmod 4755 "$VIRTUAL_MAC_SOFTNET"; refuses "is not the version that was checked"
echo "stand-in" > "$VIRTUAL_MAC_SOFTNET"; chmod 4755 "$VIRTUAL_MAC_SOFTNET"
for path in "$VIRTUAL_MAC_SOFTNET" "$folder/rights" "$folder" /; do
    for rights in "501 755" "0 775" "0 757"; do
        echo "$path" > "$FAKE/loose"
        echo "$rights" > "$FAKE/loose-rights"
        refuses "Somebody else than the administrator can change $path,"
    done
done
reset
ln -s "$folder/rights" "$folder/rights-link"
VIRTUAL_MAC_SOFTNET="$folder/rights-link/softnet" refuses "is a link"
# Without a stand-in for the owner of the files.
script=Scripts/virtual-mac.sh refuses "Somebody else than the administrator can change"
VIRTUAL_MAC_FREE_SPACE=999999999 refuses "GiB free"
for name in FREE_SPACE CPUS REMOVE_TRIES ABSENT_TRIES; do (export "VIRTUAL_MAC_$name=0"; refuses "VIRTUAL_MAC_$name must be a number"); done
VIRTUAL_MAC_PORTS="22 x" refuses "VIRTUAL_MAC_PORTS must be numbers"
VIRTUAL_MAC_PUBLIC=router refuses "VIRTUAL_MAC_PUBLIC must be an address"
for name in ANSWER_LIMIT JOB_LIMIT PROBE_LIMIT PAUSE; do (export "VIRTUAL_MAC_$name=0s"; refuses "VIRTUAL_MAC_$name must be like 30m"); done
VIRTUAL_MAC_ABSENT_TRIES=4 refuses "VIRTUAL_MAC_ABSENT_TRIES must not be more"
for block in 203.0.113.7 "203.0.113.7/32 --net-bridged=en0" ,; do VIRTUAL_MAC_BLOCK="$block" refuses "VIRTUAL_MAC_BLOCK must be like"; done
VIRTUAL_MAC_LABEL=xcode-27 refuses "VIRTUAL_MAC_LABEL must"
VIRTUAL_MAC_FOLDER="$folder/unplugged/OmniSpaceWM-virtual-macs" refuses "Is the drive connected?"
VIRTUAL_MAC_FOLDER="$folder/drive" refuses "must be a full path that ends with OmniSpaceWM-virtual-macs"
# A network that is not in the list, also at the other end of a VPN, or behind a mask that is too wide.
for network in "inet 203.0.113.7 netmask 0xffffff00" "inet 10.1.1.1 --> 203.0.113.7 netmask 0xffffffff" "inet 172.31.0.1 netmask 0xffe00000"; do
    reset
    printf 'utun7: flags\n\t%s\n' "$network" >> "$FAKE/networks"
    refuses "in the list of blocked ones: utun7. Add it"
done
VIRTUAL_MAC_BLOCK=172.0.0.0/8 "$script" check > "$folder/output" 2>&1 || fail "a network counts as open although it is in VIRTUAL_MAC_BLOCK"
# The same for a route, in every way that netstat writes it.
for to in 203.0.113 203.0.113.7/32 203.0.113/25 11 172 172.16/11 0/1 128.0/1; do
    reset; echo "$to 10.1.1.1 UGSc utun7" >> "$FAKE/routes"; refuses "in the list of blocked ones: utun7 (route). Add it"
done
reset; echo "203.0.113.7 10.1.1.1 UGHS utun7" >> "$FAKE/routes"; refuses "in the list of blocked ones: utun7 (route). Add it"
reset; echo "203.0.113 10.1.1.1 UGSc utun7" >> "$FAKE/routes"
VIRTUAL_MAC_BLOCK=203.0.113.0/24 "$script" check > "$folder/output" 2>&1 || fail "a route counts as open although it is in VIRTUAL_MAC_BLOCK"
# Without a size, the first number says how large the network is, and H that it is one address.
for route in "11 11.0.0.0/9" "130 130.0.0.0/17" "203.0.113 203.0.113.0/25"; do
    reset; echo "${route% *} 10.1.1.1 UGSc utun7" >> "$FAKE/routes"
    VIRTUAL_MAC_BLOCK="${route#* }" refuses "in the list of blocked ones: utun7 (route). Add it"
done
reset; echo "11.1.1.7 10.1.1.1 UGHS utun7" >> "$FAKE/routes"
VIRTUAL_MAC_BLOCK=11.1.1.7/32 "$script" check > "$folder/output" 2>&1 || fail "one address counts as a whole network"
# What cannot be read is not passed over.
reset; echo "10&0xff00ff00 10.1.1.1 UGSc utun7" >> "$FAKE/routes"; refuses "utun7 (unreadable route)"
reset; printf 'utun7: flags\n\tinet 10.1.1.1 netmask 255.0.0.0\n' >> "$FAKE/networks"; refuses "utun7 (unreadable)"
reset; grep -v default "$FAKE/routes" > "$FAKE/routes.new"; mv "$FAKE/routes.new" "$FAKE/routes"; refuses "in the list of blocked ones: unknown"
reset; echo 203.0.113.1 > "$FAKE/gateway"; refuses "in the list of blocked ones: router. Add it"
reset; : > "$FAKE/networks"; refuses "in the list of blocked ones: unknown"
# Silence inside means nothing if these are silent here too.
reset; echo "192.168.77.7 ping" > "$FAKE/answering"; refuses "The router does not answer this Mac"
reset; echo "192.168.77.1 53" > "$FAKE/answering"; refuses "This Mac does not answer at its own address"
reset; echo "Firewall stealth mode is on" > "$FAKE/stealth"; refuses "in stealth mode"
for answer in "192.168.77.1 ping" "192.168.77.1 22 refused" "192.168.77.1 5900"; do
    reset; printf '%s\n' "$answer" "192.168.77.7 443 refused" > "$FAKE/answering"
    "$script" check > "$folder/output" 2>&1 || fail "this is an answer too: $answer"
done
reset
mkdir "$folder/link"
ln -s "$drive" "$folder/link/OmniSpaceWM-virtual-macs"
VIRTUAL_MAC_FOLDER="$folder/link/OmniSpaceWM-virtual-macs" refuses "is a link"
ln -s "$folder/drive" "$folder/other-drive"
VIRTUAL_MAC_FOLDER="$folder/other-drive/OmniSpaceWM-virtual-macs" refuses "is really in another place" clean
[[ ! -s "$FAKE/calls" ]] || fail "it called Tart although the folder is in another place"
mv "$vms/ospark-base" "$folder/base"
if "$script" check > "$folder/output" 2>&1; then fail "it runs without an image"; fi
grep -q "There is no prepared image" "$folder/output" || fail "it does not say that the image is missing"
mv "$folder/base" "$vms/ospark-base"

echo "- A run that is stopped halfway leaves nothing, and one that is killed is cleaned up by the next start"
# Usage: stopped SIGNAL FILE
stopped() {
    start_until "$2"
    kill "-$1" "$running"
    if wait "$running"; then fail "a stopped run counts as passed"; fi
}
for signal in INT TERM HUP; do
    reset
    touch "$FAKE/hang"
    [[ $signal != TERM ]] || touch "$FAKE/slow-cancel"
    stopped $signal working
    nothing_left "stopped with $signal"
    [[ "$(jq -r '.jobs[0].conclusion' "$FAKE/github")" == cancelled ]] || fail "GitHub still waits for the stopped run"
    [[ "$(grep -c "/force-cancel" "$FAKE/calls")" == "$([[ $signal == TERM ]] && echo 1 || echo 0)" ]] || fail "$signal: the wrong way to cancel"
done
reset
stopped INT started
nothing_left "stopped early"
# Something stopped the program that waits for the job, as with Ctrl-Z.
reset
touch "$FAKE/hang"
start_until working
kill -STOP "$(pgrep -P "$running" -f " guest run ")"
kill -INT "$running"
for ((i = 0; i < 150; i++)); do kill -0 "$running" 2> /dev/null || break; sleep 0.1; done
! kill -0 "$running" 2> /dev/null || { kill -9 "$running"; fail "it waits forever for a stopped program"; }
nothing_left "stopped program"

# Killed while it tries the network. Nothing of it may keep the lock, although the try goes on for a moment.
reset
touch "$FAKE/slow-network"
start_until trying
kill -9 "$running"
wait "$running" 2> /dev/null || true
"$script" clean > "$folder/output" 2>&1 || fail "something of a killed run keeps the lock"
nothing_left "killed while it tried the network"

# The part that ends a program in time, alone. First without news of the ended program, then with a signal that comes before
# there is a program.
sed -n "/^watchdog='$/,/;'$/p" Scripts/virtual-mac.sh > "$folder/watchdog"
. "$folder/watchdog"
# Usage: watched COMMAND ...   Ends it after 10 seconds.
watched() {
    perl -e '$child = fork; exec @ARGV if !$child; $SIG{ALRM} = sub { kill "KILL", $child; exit 99 }; alarm 10; waitpid $child, 0; exit($? >> 8)' "$@"
}
status=0; watched perl -e '$SIG{CHLD} = "IGNORE";'"$watchdog" 5 /usr/bin/true || status=$?
[[ $status != 0 && $status != 99 ]] || fail "it waits forever for a program that is gone: $status"
status=0; watched perl -e "$watchdog" 5 /bin/bash -c 'exit 7' || status=$?
[[ $status == 7 ]] || fail "it loses the status of the program: $status"
early="${watchdog/defined(\$child = fork)/kill(\"TERM\", \$\$); defined(\$child = fork)}"
[[ "$early" != "$watchdog" ]] || fail "the signal is not in its place"
status=0; watched perl -e "$early" 5 /usr/bin/touch "$FAKE/too-late" || status=$?
[[ $status != 0 && $status != 99 && ! -e "$FAKE/too-late" ]] || fail "a signal that comes early is lost: $status"

reset
touch "$FAKE/hang"
start_until working
refuses "Another run uses the virtual Mac now"
kill -9 "$running"
wait "$running" 2> /dev/null || true
left="$(ls "$drive/copies")"
[[ "$left" =~ ^ospark-check-100-[0-9a-f]{8}$ && -e "$vms/$left" ]] || fail "nothing was left of the killed run: $left"
guest="$(< "$vms/$left/running")"
for ((i = 0; i < 100; i++)); do kill -0 "$guest" 2> /dev/null || break; sleep 0.1; done
! kill -0 "$guest" 2> /dev/null || fail "the virtual Mac of a killed run goes on"
[[ "$(< "$drive/copies/$left/registered")" == "owner/tools 23" ]] || fail "the note does not say which runner it is"
[[ "$(ls "$drive/copies/$left" | xargs)" == "registered tart.log" ]] || fail "half of a note is left"
# With the pattern, but nobody wrote it down.
other="$vms/ospark-check-7-01234567"
mkdir "$other"
# Also without Softnet.
# The note says in which repository, whatever the settings say now.
# What only the image for the app needs does not count either.
VIRTUAL_MAC_DISPLAY=x VIRTUAL_MAC_APP_BRANCH=-x VIRTUAL_MAC_APP_PREPARE_LIMIT=x VIRTUAL_MAC_SOUND_LIMIT=x \
    VIRTUAL_MAC_REPOSITORY=owner/other VIRTUAL_MAC_SOFTNET="$folder/rights/none/softnet" "$script" clean > "$folder/output" 2>&1 || fail "the clean-up failed"
grep -q "An earlier run ended without cleaning up: $left" "$folder/output" || fail "it did not name what was left"
grep -q "Not deleted, because no run wrote it down: ospark-check-7-01234567" "$folder/output" || fail "it did not name the other one"
[[ -d "$other" ]] || fail "it deleted one that nobody wrote down"
rmdir "${other:?}"
nothing_left "killed"

# Tart refuses to stop the one of a killed run.
reset
touch "$FAKE/hang" "$FAKE/stubborn"
start_until working
guest="$(cat "$vms/ospark-check-"*/running)"
kill -9 "$running"
wait "$running" 2> /dev/null || true
for ((i = 0; i < 100; i++)); do kill -0 "$guest" 2> /dev/null || break; sleep 0.1; done
! kill -0 "$guest" 2> /dev/null || fail "the virtual Mac of a killed run goes on because Tart did not stop it"
"$script" clean > "$folder/output" 2>&1 || fail "the clean-up failed after Tart refused"
nothing_left "killed, and Tart refused"

# While it copies, nothing else may clean up, because the copy could appear later.
reset
touch "$FAKE/slow-copy"
perl -e 'exec @ARGV' "$script" check > "$folder/output" 2>&1 < /dev/null &
running=$!
for ((i = 0; i < 200; i++)); do ! grep -q "^tart clone" "$FAKE/calls" || break; sleep 0.1; done
kill -9 "$running"
wait "$running" 2> /dev/null || true
refuses "Another run uses the virtual Mac now" clean
for ((i = 0; i < 100; i++)); do ! "$script" clean > "$folder/output" 2>&1 || break; sleep 0.2; done
grep -q "is deleted" "$folder/output" || fail "the copy that came later is still there"
nothing_left "killed while it copied"

# Only the number says which runner is ours, not the name. What cannot be decided is left, with what to do by hand.
reset
touch "$FAKE/hang"
start_until working
kill -9 "$running"
wait "$running" 2> /dev/null || true
left="$(ls "$drive/copies")"
# Usage: undecided TEXT
undecided() {
    if "$script" clean > "$folder/output" 2>&1; then fail "it goes on, and should have said: $1"; fi
    grep -F "$1" "$folder/output" | grep -qF "Look at $drive/copies/$left/registered, and on GitHub" || fail "it does not say what to do: $1"
    ! grep -q "DELETE" "$FAKE/calls" || fail "it removed another runner: $1"
}
change '.runners[0].name = "another"'
undecided "runner 23 on GitHub is not $left"
for text in "" nonsense "owner/tools x"; do echo "$text" > "$drive/copies/$left/registered"; undecided "cannot be read"; done
echo "owner/tools 23" > "$drive/copies/$left/registered"
# Without an answer it is not gone.
touch "$FAKE/no-word"
undecided "could not be removed"
mv "$FAKE/no-word" "$FAKE/word"
echo half > "$drive/copies/$left/registered.new"
change ".runners[0] = {id: 24, name: \"$left\"}"
"$script" clean > "$folder/output" 2>&1 || fail "the clean-up failed although our runner is gone"
! grep -q "DELETE" "$FAKE/calls" || fail "it removed another runner with this name"
change '.runners = []'
nothing_left "another runner"

# A registration that GitHub does not remove is said, and tried again.
reset
touch "$FAKE/stuck" "$FAKE/hang"
stopped INT working
grep -q "could not be removed. The next start tries it again" "$folder/output" || fail "it hides that a runner is left"
[[ "$(ls "$vms" | xargs)" == "of-the-owner ospark-base" ]] || fail "the virtual Mac was left with the runner"
if "$script" check > "$folder/output" 2>&1; then fail "it starts although a runner is left"; fi
grep -q "Not everything of the earlier run could be removed" "$folder/output" || fail "it does not say why it stops"
mv "$FAKE/stuck" "$FAKE/not-stuck"
"$script" clean > "$folder/output" 2>&1 || fail "the second clean-up failed"
nothing_left "removed later"

echo "- Nothing is deleted that this script did not make"
reset
for name in ospark-base of-the-owner "ospark-check-1-0123456" x..x; do
    note="$drive/copies/$name"
    mkdir "$note"
    refuses "was not made here" clean
    rmdir "${note:?}"
done
mkdir "$folder/elsewhere"
echo keep > "$folder/elsewhere/disk"
note="$drive/copies/ospark-check-1-01234567"
link="$vms/ospark-check-1-01234567"
ln -s "$folder/elsewhere" "$note"
refuses "was not made here" clean
unlink "$note"
mkdir "$note"
ln -s "$folder/elsewhere" "$link"
if "$script" clean > "$folder/output" 2>&1; then fail "it follows a link"; fi
grep -q "is a link, so it is not deleted" "$folder/output" || fail "it does not name the link"
[[ "$(< "$folder/elsewhere/disk")" == keep && -L "$link" ]] || fail "it deleted through a link"
unlink "$link"
rmdir "${note:?}"
mv "$drive/lock" "$folder/lock"
ln -s "$folder/elsewhere/disk" "$drive/lock"
refuses "is a link, so nothing was changed" clean
[[ "$(< "$folder/elsewhere/disk")" == keep ]] || fail "it wrote through a link"
unlink "$drive/lock"
mv "$folder/lock" "$drive/lock"
mkdir -p "$drive/tart/tmp" "$drive/tart/cache"
for place in copies download tart tart/vms tart/tmp tart/cache; do
    mv "$drive/$place" "$folder/moved"
    ln -s "$folder/moved" "$drive/$place"
    : > "$FAKE/calls"
    if "$script" clean > "$folder/output" 2>&1; then fail "it goes on although this is a link: $place"; fi
    grep -qF "$drive/$place is a link, so nothing was changed" "$folder/output" || fail "it does not name the link: $place"
    [[ ! -s "$FAKE/calls" ]] || fail "it called Tart although this is a link: $place"
    unlink "$drive/$place"
    mv "$folder/moved" "$drive/$place"
done
nothing_left "links"

echo "- The image is prepared from the downloaded one, without a network"
reset
export VIRTUAL_MAC_RUNNER=1.2.3 VIRTUAL_MAC_RUNNER_CHECKSUM
archive="$drive/download/actions-runner-osx-arm64-1.2.3.tar.gz"
head -c 2500000 /dev/urandom > "$archive"
VIRTUAL_MAC_RUNNER_CHECKSUM="$(shasum -a 256 < "$archive" | cut -d ' ' -f 1)"
refuses "There is a prepared image already" prepare
mv "$vms/ospark-base" "$folder/base"
prepare() { "$script" prepare > "$folder/output" 2>&1 < /dev/null; }
if prepare; then fail "it prepares without the downloaded image"; fi
grep -q "is not downloaded" "$folder/output" || fail "it does not say that the image is missing"
sed -nE 's/^source_image="\$\{VIRTUAL_MAC_SOURCE:-(.+)\}"$/\1/p' Scripts/virtual-mac.sh > "$FAKE/downloaded"
[[ -s "$FAKE/downloaded" ]] || fail "the script names no image"
sed -nE 's/^source_digest=.*-(sha256:[0-9a-f]+)}"$/\1/p' Scripts/virtual-mac.sh > "$FAKE/digest"
[[ -s "$FAKE/digest" ]] || fail "the script has no digest"
if VIRTUAL_MAC_RUNNER_CHECKSUM="$sum" prepare; then fail "it takes a runner with another checksum"; fi
grep -q "another checksum" "$folder/output" || fail "it does not name the checksum"
digest="$(< "$FAKE/digest")"
echo "sha256:$sum" > "$FAKE/digest"
if prepare; then fail "it takes another image with the same name"; fi
grep -q "is not the image that was checked" "$folder/output" || fail "it does not say that the image is another one"
! grep -q "tart clone" "$FAKE/calls" || fail "it copied before it checked"
# The download gets its name only after its checksum was compared, and nothing else is overwritten.
mv "$archive" "$FAKE/right"
echo "$digest" > "$FAKE/digest"
echo "something else" > "$FAKE/download"
if prepare; then fail "it takes a download with another checksum"; fi
grep -q "The download of the runner has another checksum" "$folder/output" || fail "it does not say that the download is wrong"
[[ -z "$(ls "$drive/download")" ]] || fail "a wrong download stays: $(ls "$drive/download")"
touch "$FAKE/no-internet" "$drive/download/ospark-runner-part.abc123" "$drive/download/ospark-runner-part.notes" \
    "$drive/download/ospark-runner-part.notes.abc123" "$drive/download/of-the-owner"
if prepare; then fail "it goes on without a download"; fi
[[ "$(ls "$drive/download" | xargs)" == "of-the-owner ospark-runner-part.notes ospark-runner-part.notes.abc123" ]] || fail "a part of a download stays, or something else is gone"
rm "$drive/download/ospark-runner-part.notes" "$drive/download/ospark-runner-part.notes.abc123"
mv "$FAKE/no-internet" "$FAKE/internet"
cp "$FAKE/right" "$FAKE/download"
sed -nE 's/^source_digest=.*-(sha256:[0-9a-f]+)}"$/\1/p' Scripts/virtual-mac.sh > "$FAKE/digest"
echo 1 > "$FAKE/prepares"
if prepare; then fail "an image that is not ready counts"; fi
[[ "$(ls "$vms")" == of-the-owner && -z "$(ls "$drive/copies")" ]] || fail "it left an image that is not ready"
echo 0 > "$FAKE/prepares"
echo 1 > "$FAKE/ends"
if prepare; then fail "an image that crashed at the end counts"; fi
grep -q "did not end as it should" "$folder/output" || fail "it does not say that the end was wrong"
[[ "$(ls "$vms")" == of-the-owner && -z "$(ls "$drive/copies")" ]] || fail "it left an image that crashed"
echo 0 > "$FAKE/ends"
: | tee "$FAKE/received-runner" > "$FAKE/calls"
VIRTUAL_MAC_PART=1 prepare || fail "the image was not prepared"
[[ "$(ls "$vms" | xargs)" == "of-the-owner ospark-base" && "$(< "$vms/ospark-base/disk")" == $'copy\nchanged' ]] || fail "there is no prepared image"
[[ -z "$(ls "$drive/copies")" && "$(ls "$drive/download" | xargs)" == "${archive##*/} of-the-owner" ]] || fail "a note or a part of the download is left"
grep -q "^tart clone ghcr.io/cirruslabs/macos-golden-gate-xcode@$digest ospark-check-0-" "$FAKE/calls" || fail "it copied by a name that can change its meaning"
cmp "$archive" "$FAKE/received-runner" || fail "the runner did not arrive in one piece"
[[ "$(grep -c " guest take" "$FAKE/calls")" == 3 ]] || fail "the runner was not sent in parts"
started="$(grep "^tart run" "$FAKE/calls" | tail -1)"
[[ "$started" =~ ^tart\ run\ ospark-check-0-[0-9a-f]{8}\ $options\ --net-fd=[0-9]+$ ]] || fail "it prepares with a network: $started"
mv "$vms/ospark-base" "$folder/prepared"
mv "$folder/base" "$vms/ospark-base"
nothing_left "prepared"

echo "- The image for the app is made from the prepared one, with a closed network"
reset
refuses "There is no prepared image. See" check-app
unset VIRTUAL_MAC_RUNNER VIRTUAL_MAC_RUNNER_CHECKSUM
prepare_app() { "$script" prepare-app > "$folder/output" 2>&1 < /dev/null; }
VIRTUAL_MAC_SOFTNET="$folder/rights/none/softnet" refuses "Softnet is not installed" prepare-app
for size in 1920 1920x1080px 0x1080 "1920x1080 --disk=x"; do VIRTUAL_MAC_DISPLAY="$size" refuses "VIRTUAL_MAC_DISPLAY must be like" prepare-app; done
for name in "" a..b -x 'a$b' "a b"; do [[ -z "$name" ]] || VIRTUAL_MAC_APP_BRANCH="$name" refuses "VIRTUAL_MAC_APP_BRANCH must be" prepare-app; done
for name in APP_PREPARE_LIMIT SOUND_LIMIT; do (export "VIRTUAL_MAC_$name=0s"; refuses "VIRTUAL_MAC_$name must be like 30m" prepare-app); done
VIRTUAL_MAC_LIX_CHECKSUM=x refuses "is not one" prepare-app
VIRTUAL_MAC_SOUND=../x refuses "is not one" prepare-app
moved push stranger "$commit"; refuses "it was not the owner who brought dev to commit ${commit:0:9}" prepare-app
# GitHub could still name an earlier change, or the branch could be gone.
moved push owner "$sum"; refuses "GitHub does not say who brought dev to commit ${commit:0:9}" prepare-app
moved push owner "$commit" refs/tags/dev; refuses "GitHub does not say who brought dev to commit ${commit:0:9}" prepare-app
reset; echo '{}' > "$FAKE/tips"; refuses "GitHub does not know the branch dev" prepare-app
echo '{"dev": "short"}' > "$FAKE/tips"; refuses "GitHub does not know the branch dev" prepare-app
reset
mv "$vms/ospark-base" "$folder/base"
if prepare_app; then fail "it makes the image for the app out of nothing"; fi
grep -q "There is no prepared image to start from" "$folder/output" || fail "it does not say what is missing"
mv "$folder/base" "$vms/ospark-base"
reset; touch "$FAKE/open"
if prepare_app; then fail "it prepares with an open network"; fi
! grep -q " guest prepare-app" "$FAKE/calls" || fail "it installs with an open network"
nothing_left "an open network"
reset; echo 1 > "$FAKE/prepares"
if prepare_app; then fail "an image for the app that is not ready counts"; fi
nothing_left "an image for the app that is not ready"
reset; touch "$FAKE/slow-prepare"
VIRTUAL_MAC_APP_PREPARE_LIMIT=20s start_until preparing prepare-app; echo "203.0.113 10.1.1.1 UGSc utun7" >> "$FAKE/routes"
if wait "$running"; then fail "it prepares with a route that is not blocked"; fi
grep -q "so it is stopped: utun7 (route)" "$folder/output" || fail "it does not say why it stopped preparing"
nothing_left "a new route while it prepares"
reset
prepare_app || fail "the image for the app was not prepared"
[[ "$(ls "$vms" | xargs)" == "of-the-owner omnispacewm-base ospark-base" && "$(< "$vms/omnispacewm-base/disk")" == $'copy\nchanged' ]] || fail "there is no image for the app"
[[ -z "$(ls "$drive/copies")" ]] || fail "a note is left of the image for the app"
kept "the image for the app"
name="$(sed -nE 's/^tart clone ospark-base (ospark-check-0-[0-9a-f]{8})$/\1/p' "$FAKE/calls")"
[[ -n "$name" ]] || fail "it copied something else"
grep -qx "tart set $name --cpu 6 --memory 16384 --display 1920x1080px" "$FAKE/calls" || fail "it has another size: $(grep "^tart set" "$FAKE/calls")"
[[ "$(grep "^tart run" "$FAKE/calls")" == "tart run $name $options --net-softnet --net-softnet-block=@host,$home" ]] || fail "it prepares with other options"
grep -qE " guest prepare-app owner/tools $commit [0-9.]+ [0-9a-f]{64} [0-9a-f]{64} [0-9.]+ [0-9a-f]{64} 30 1$" "$FAKE/calls" || fail "it installs something else"
[[ "$(grep -n -m 1 " guest closed " "$FAKE/calls" | cut -d : -f 1)" -lt "$(grep -n -m 1 " guest prepare-app " "$FAKE/calls" | cut -d : -f 1)" ]] || fail "it installs before the network was tried"
: > "$FAKE/calls"
if prepare_app; then fail "it replaces the image for the app"; fi
grep -q "There is a prepared image for the app already" "$folder/output" || fail "it does not say that there is one"

echo "- A push of the app to any branch of ours gets a copy of that image, and nothing else does"
for_app() {
    reset
    change '.runs[0] += {path: ".github/workflows/app-check.yml", head_branch: "topic/1.2-check"} | .jobs[0].labels = ["omnispacewm-virtual-mac"]'
}
# The stand-in for the base of the app stays from here on.
echo keep > "$vms/omnispacewm-base/disk"
left_from_app() {
    [[ "$(ls "$vms" | xargs)" == "of-the-owner omnispacewm-base ospark-base" && "$(< "$vms/omnispacewm-base/disk")" == keep ]] || fail "$1: a virtual Mac is left, or an image changed"
    [[ -z "$(ls -A "$drive/copies")" && "$(jq '.runners | length' "$FAKE/github")" == 0 ]] || fail "$1: a note or a runner is left"
    kept "$1"
}
for_app
# One for the tools can wait at the same time.
change '.runs += [.runs[0] + {id: 300, path: ".github/workflows/check.yml", head_branch: "ospark"}] | .jobs += [.jobs[0] + {id: 3001, run_id: 300, labels: ["ospark-virtual-mac"]}]'
"$script" check-app > "$folder/output" 2>&1 || fail "a good run of the app failed"
left_from_app "passed"
grep -q "^tart clone omnispacewm-base ospark-check-100-" "$FAKE/calls" || fail "the app got another image"
[[ "$(jq -c .labels "$FAKE/asked")" == '["omnispacewm-virtual-mac"]' ]] || fail "the runner for the app has another label"
grep -q " guest run owner/tools 100 2 check $commit topic/1.2-check 1$" "$FAKE/calls" || fail "it described another job of the app"
grep -qE "The drive has [0-9]+ GiB free at the end" "$folder/output" || fail "it does not say how much space is left"
[[ "$(jq -r '.jobs[] | select(.id == 3001).status' "$FAKE/github")" == queued ]] || fail "the check of the tools was touched"
# In an address, a + could mean a space.
for name in a+b@c=d,e _release +x; do
    for_app; change ".runs[0].head_branch = \"$name\""
    "$script" check-app > "$folder/output" 2>&1 || fail "a branch of the app is refused: $name"
    grep -qF " guest run owner/tools 100 2 check $commit $name 1" "$FAKE/calls" || fail "it described another branch of the app: $name"
done
# It has the source and the tools of one repository.
for_app; VIRTUAL_MAC_REPOSITORY=owner/other refuses "There is no prepared image. See" check-app
for_app; echo failure > "$FAKE/conclusion"
if "$script" check-app > "$folder/output" 2>&1; then fail "a failed check of the app counts as passed"; fi
grep -q "The check did not pass: failure" "$folder/output" || fail "it does not say that the check of the app failed"
left_from_app "failed"
for_app; touch "$FAKE/hang"
perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' "$script" check-app > "$folder/output" 2>&1 < /dev/null &
running=$!
for ((i = 0; i < 200; i++)); do [[ ! -e "$FAKE/working" ]] || break; sleep 0.1; done
kill -INT "$running"
if wait "$running"; then fail "a stopped check of the app counts as passed"; fi
[[ "$(jq -r '.jobs[0].conclusion' "$FAKE/github")" == cancelled ]] || fail "GitHub still waits for the stopped check of the app"
left_from_app "stopped"
# Usage: refused_app CHANGE TEXT
refused_app() { for_app; change "$1"; refuses "$2" check-app; }
refused_app '.runs[0].event = "pull_request"' "it was not started by a push"
refused_app '.runs[0].path = ".github/workflows/check.yml"' "it is another workflow"
refused_app '.runs[0].head_repository.full_name = "stranger/tools"' "it comes from another repository"
refused_app '.runs[0].actor.login = "stranger"' "it was not started by the owner"
refused_app '.runs[0].triggering_actor.login = "stranger"' "it was not started by the owner"
for name in 'a$(b)' 'a"b' 'a b' a..b -x; do
    for_app; jq --arg name "$name" '.runs[0].head_branch = $name' "$FAKE/github" > "$FAKE/github.new"; mv "$FAKE/github.new" "$FAKE/github"
    refuses "the name of its branch has unusual characters" check-app
done
refused_app '.runs[0].head_branch = null' "the name of its branch has unusual characters"
refused_app '.jobs[0].labels = ["ospark-virtual-mac"]' "Is the variable APP_CHECK_RUNNER of the repository omnispacewm-virtual-mac?"
refused_app '.jobs[1].labels = ["self-hosted"]' "More than one job could take this runner"
for_app; echo diverged > "$FAKE/place"; refuses "is not on the branch topic/1.2-check" check-app
# The command for the tools does not take the app.
for_app; refuses "No check waits for this virtual Mac. Is the variable CHECK_RUNNER of" check
mv "$vms/omnispacewm-base" "$folder/app-base"

echo "- The script for the inside refuses on a real Mac, and lets no other job in"
reset
printf '#!/bin/bash\ncat "$FAKE/virtual"\n' > "$folder/bin/sysctl"
# Instead of the programs that change a Mac. The one for rights only writes down what it should do.
cat > "$folder/bin/sudo" <<'RIGHTS'
#!/bin/bash
echo "$*" >> "$FAKE/rights"
[[ "$2" != tee ]] || cat > /dev/null
[[ "$2" != spctl || -e "$FAKE/no-gatekeeper" ]] || echo "assessments enabled" > "$FAKE/gatekeeper"
if [[ "$2" == */shutdown ]]; then
    echo "SHUTTING DOWN"
    # Nothing here goes off. After some tries, the one that waits for it is ended.
    [[ "$(grep -c shutdown "$FAKE/rights")" -lt 3 ]] || { [[ -e "$FAKE/later-step" ]] || touch "$FAKE/blocked"; kill -9 "$PPID"; }
    exit 1
fi
RIGHTS
# Nothing above this check, because it could itself run in a real runner, which must not be ended.
export TOP=$$
printf '#!/bin/bash\n[[ "${*: -1}" == "$TOP" ]] || exec /bin/ps "$@"\n' > "$folder/bin/ps"
printf '#!/bin/bash\ncat "$FAKE/gatekeeper"\n' > "$folder/bin/spctl"
printf '#!/bin/bash\ncat "$FAKE/macos"\n' > "$folder/bin/sw_vers"
printf '#!/bin/bash\nprintf "An asterisk (*) denotes that a service is disabled.\\nEthernet\\n*Old one\\nWi-Fi 2\\n"\n' > "$folder/bin/networksetup"
chmod +x "$folder/bin/"*
mark="$folder/mark"
sed "s|/usr/sbin/sysctl |$folder/bin/sysctl |; s|/bin/ps |$folder/bin/ps |g; s|/usr/bin/sudo |$folder/bin/sudo |; s|/sbin/shutdown |$folder/none/shutdown |
    s|^mark=.*|mark='$mark'|; s|/Applications/|$folder/applications/|g
    s|^    export DEVELOPER_DIR=.*|    :|" Scripts/virtual-mac-guest.sh > "$folder/scripts/guest.sh"
# That folder has no Xcode in it, which git and make would look for.
# Otherwise this check could turn off the Mac that it runs on.
! sed "s|$folder/||g" "$folder/scripts/guest.sh" | grep -E '(/usr/bin|/usr/sbin|/sbin)/(sysctl|sudo|shutdown)|/bin/ps|"/Library' || fail "not every stand-in is in its place"
[[ "$(PATH="$PATH:/usr/sbin:/sbin" command -v sudo)" == "$folder/bin/sudo" ]] || fail "the stand-in for the rights is not found first"
export HOME="$folder/home"
mkdir -p "$HOME/ospark-runner"
# After the script that the runner starts first, it goes on with later steps, whatever the first one says. One shell can be in
# between, whose end is all that the runner waits for.
cat > "$HOME/ospark-runner/run.sh" <<'RUNNER'
#!/bin/bash
printf '%s' "$ACTIONS_RUNNER_INPUT_JITCONFIG" > "$FAKE/received"
[[ $# == 0 ]] || exit 1
start='bash --noprofile --norc -e -o pipefail "$ACTIONS_RUNNER_HOOK_JOB_STARTED"'
[[ ! -e "$FAKE/between" ]] || start="bash -c '$start; true'"
(exec -a "$HOME/ospark-runner/bin/$(cat "$FAKE/worker")" bash -c "$start; touch \"\$FAKE/later-step\"")
RUNNER
chmod +x "$HOME/ospark-runner/run.sh"
touch "$mark"
guest() { bash "$folder/scripts/guest.sh" "$@" > "$folder/output" 2>&1; }
echo 0 > "$FAKE/virtual"
echo Runner.Worker > "$FAKE/worker"
job=(run owner/tools 100 2 check "$commit" ospark 1)
# A busy Mac can need more than a second to start a stand-in.
closed=(closed 1 1 4 1 "22 80" 192.0.2.9 192.168.77.1 192.168.77.7)
for command in take "prepare x" "prepare-app owner/tools $commit 1 $sum $sum 1 $sum 1 1" shutdown "${closed[*]}" "${job[*]}"; do
    if guest $command < /dev/null; then fail "it runs on a real Mac: $command"; fi
    grep -q "only for inside the virtual Mac" "$folder/output" || fail "it does not say why: $command"
done
[[ ! -e "$FAKE/rights" ]] || fail "it changes a real Mac: $(< "$FAKE/rights")"
echo 1 > "$FAKE/virtual"
export GITHUB_REPOSITORY=owner/tools GITHUB_RUN_ID=100 GITHUB_RUN_ATTEMPT=2 GITHUB_JOB=check GITHUB_SHA="$commit" GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/ospark
guest "${job[@]}" <<< "$SECRET" || fail "the right job is refused"
[[ -e "$FAKE/later-step" ]] || fail "the right job does not go on"
[[ "$(< "$FAKE/received")" == "$SECRET" ]] || fail "the runner did not get the registration"
! grep -qF "$SECRET" "$folder/output" || fail "the registration was printed"
[[ ! -e "$FAKE/rights" ]] || fail "the right job turns the virtual Mac off"
# Branches can have other characters in their names.
for name in topic/1.2-check a+b@c=d,e _release +x; do
    rm -f "${FAKE:?}/later-step"
    (export GITHUB_REF="refs/heads/$name"; guest run owner/tools 100 2 check "$commit" "$name" 1 <<< "$SECRET") || fail "a branch is refused: $name"
    [[ -e "$FAKE/later-step" ]] || fail "the job of a branch does not go on: $name"
done
for name in 'a$(b)' 'a"b' 'a b' ""; do
    if guest run owner/tools 100 2 check "$commit" "$name" 1 <<< "$SECRET"; then fail "it takes a branch with this name: $name"; fi
    grep -q "The job is not described as it should be" "$folder/output" || fail "it does not say why: $name"
done
# Another job never comes to a later step, even if neither the runner nor the machine can be ended by name.
for wrong in GITHUB_REPOSITORY=stranger/tools GITHUB_RUN_ID=101 GITHUB_RUN_ATTEMPT=1 GITHUB_JOB=other GITHUB_SHA=1 GITHUB_EVENT_NAME=pull_request GITHUB_REF=refs/tags/ospark; do
    rm -f "${FAKE:?}/rights" "${FAKE:?}/later-step" "${HOME:?}/other-job"
    # Every second time with a shell in between.
    if [[ -e "$FAKE/between" ]]; then mv "$FAKE/between" "$FAKE/direct"; else touch "$FAKE/between"; fi
    status=0
    (export "${wrong?}"; guest "${job[@]}" <<< "$SECRET") || status=$?
    [[ $status == 3 ]] || fail "another job gets in, or the host cannot know it: $wrong, $status"
    [[ ! -e "$FAKE/later-step" ]] || fail "a step of another job runs: $wrong"
    grep -q "gave the virtual Mac another job" "$folder/output" || fail "it does not say why: $wrong"
    for ((i = 0; i < 100; i++)); do [[ "$(grep -cs shutdown "$FAKE/rights" || true)" -lt 3 ]] || break; sleep 0.1; done
    [[ "$(grep -c -- "-n $folder/none/shutdown -h now" "$FAKE/rights")" -ge 3 ]] || fail "it does not try again to turn the machine off: $wrong"
    ! grep -q "SHUTTING DOWN" "$folder/output" || fail "it still writes to the runner, which could end it"
done
# Without that part of the runner, nothing is ended, and the job waits.
rm -f "${FAKE:?}/rights" "${FAKE:?}/later-step" "${FAKE:?}/blocked" "${HOME:?}/other-job"
touch "$FAKE/between"
echo something-else > "$FAKE/worker"
status=0
(export GITHUB_JOB=other; guest "${job[@]}" <<< "$SECRET") || status=$?
[[ $status == 3 && -e "$FAKE/blocked" ]] || fail "it ends something else, or lets the job go on: $status"
rm -f "${HOME:?}/other-job"
if guest "${job[@]}" < /dev/null; then fail "it starts without a registration"; fi
unlink "$mark"
if guest "${job[@]}" <<< "$SECRET"; then fail "it starts in an image without the mark"; fi
grep -q "was not prepared" "$folder/output" || fail "it does not say why"

echo "- Inside, the image gets the runner, the mark, and Gatekeeper back"
xcode="$(grep -oE -m1 'Xcode_[0-9.]+\.app' Scripts/virtual-mac-guest.sh | head -1)"
[[ -n "$xcode" ]] || fail "the guest script names no Xcode"
mkdir -p "$folder/applications/$xcode/Contents/Developer"
tar czf "$folder/runner.tar.gz" -C "$HOME/ospark-runner" run.sh
right="$(shasum -a 256 < "$folder/runner.tar.gz" | cut -d ' ' -f 1)"
# Usage: prepares [CHECKSUM]
prepares() {
    rm -rf "${HOME:?}/ospark-runner"
    rm -f "${FAKE:?}/rights" "${HOME:?}/ospark-runner.tar.gz"
    guest take < "$folder/runner.tar.gz" || fail "it does not take the runner"
    guest prepare "${1:-$right}" 1.1.1.1 9.9.9.9
}
echo 27.3 > "$FAKE/macos"
echo "assessments disabled" > "$FAKE/gatekeeper"
if prepares "$sum"; then fail "it takes a runner with another checksum"; fi
echo 26.4 > "$FAKE/macos"
if prepares; then fail "it takes another macOS"; fi
echo 27.3 > "$FAKE/macos"
touch "$FAKE/no-gatekeeper"
if prepares; then fail "it goes on without Gatekeeper"; fi
grep -q "Gatekeeper could not be turned on" "$folder/output" || fail "it does not say that Gatekeeper is off"
! grep -q "tee" "$FAKE/rights" || fail "an image without Gatekeeper gets the mark"
rm "${FAKE:?}/no-gatekeeper"
prepares || fail "the image is not prepared"
[[ -x "$HOME/ospark-runner/run.sh" ]] || fail "the runner is not there"
expected="-n true
-n spctl --global-enable
-n networksetup -setdnsservers Ethernet 1.1.1.1 9.9.9.9
-n networksetup -setdnsservers Wi-Fi 2 1.1.1.1 9.9.9.9
-n mkdir -p /usr/local/bin $folder
-n tee $mark"
[[ "$(< "$FAKE/rights")" == "$expected" ]] || fail "it changes something else, or in another order: $(< "$FAKE/rights")"

echo "- Inside, the image for the app gets Nix, Swift, the tools and a sound output, each compared with its checksum"
app="$folder/app"
mkdir -p "$app/Scripts"
# The stand-in for the rights writes none.
touch "$mark"
printf '#!/bin/bash\necho swift >> "$FAKE/installed"\nmkdir -p "$HOME/.swiftly/bin"\nprintf "#!/bin/bash\\necho \\"packages \\$*\\" >> \\"\\$FAKE/installed\\"\\n" > "$HOME/.swiftly/bin/swift"\nchmod +x "$HOME/.swiftly/bin/swift"\n' > "$app/Scripts/swift-toolchain.sh"
chmod +x "$app/Scripts/swift-toolchain.sh"
printf 'setup:\n\t@[ ! -e "$(FAKE)/no-tools" ]\n\t@echo tools >> "$(FAKE)/installed"\n' > "$app/Makefile"
printf '#!/bin/bash\ncat "$FAKE/sound"\n' > "$folder/bin/system_profiler"
# Without a name, macOS makes a folder in another place than TMPDIR.
printf '#!/bin/bash\n[[ "$*" == -d ]] && exec /usr/bin/mktemp -d "$FAKE/work.XXXXXX"\n' > "$folder/bin/mktemp"
chmod +x "$folder/bin/system_profiler" "$folder/bin/mktemp"
# The same for every download: what it does as the installer of Lix is all that counts.
printf '#!/bin/bash\necho "nix $1 $2 $3 $4 ${5##*/}" >> "$FAKE/installed"\n' > "$folder/lix"
download="$(shasum -a 256 < "$folder/lix" | cut -d ' ' -f 1)"
# Usage: prepares_app [LIX [INSTALLER [SOUND [COMMIT]]]]   In a shell of its own, because the settings of Git change.
prepares_app() {
    local status=0
    rm -rf "${HOME:?}/omnispacewm-tools" "${HOME:?}/.swiftly"
    rm -f "${FAKE:?}/rights" "${FAKE:?}/installed"
    cp "$folder/lix" "$FAKE/download"
    (
        source Scripts/plain-git.sh
        # Instead of GitHub.
        export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.file://$app.insteadOf" GIT_CONFIG_VALUE_0=https://github.com/owner/tools.git
        guest prepare-app owner/tools "${4:-$app_commit}" 9.8.7 "${1:-$download}" "${2:-$download}" 6.5.4 "${3:-$download}" 1 1
    ) || status=$?
    [[ -z "$(find "$FAKE" -name "work.*")" ]] || fail "its folder for downloads is left"
    return "$status"
}
app_commit="$(
    source Scripts/plain-git.sh
    git -C "$app" init -q
    git -C "$app" add .
    git -C "$app" -c user.name=x -c user.email=x@example.com commit -qm app
    git -C "$app" rev-parse HEAD
)"
echo "Default Output Device: Yes" > "$FAKE/sound"
prepares_app || fail "the image for the app is not prepared inside"
[[ "$(< "$FAKE/installed")" == $'nix install macos --no-confirm --nix-package-url lix.tar.xz\nswift\ntools\npackages package resolve' ]] || fail "it installs something else: $(< "$FAKE/installed")"
[[ "$(sed 's| /[^ ]*/sound.pkg| sound.pkg|' "$FAKE/rights")" == $'-n installer -pkg sound.pkg -target /\n-n killall coreaudiod' ]] || fail "it changes something else: $(< "$FAKE/rights")"
for wrong in "$sum" "$download $sum" "$download $download $sum"; do
    if prepares_app $wrong; then fail "it takes a download with another checksum: $wrong"; fi
    grep -q "This has another checksum, so it is not used: https://" "$folder/output" || fail "it does not name the wrong download"
done
if prepares_app "$download" "$download" "$download" "$commit"; then fail "it goes on without the source of the app"; fi
grep -q "The source of the app could not be downloaded" "$folder/output" || fail "it does not say that the source is missing"
echo "No device" > "$FAKE/sound"
if prepares_app; then fail "it goes on without a sound output"; fi
grep -q "macOS does not use the sound output" "$folder/output" || fail "it does not say that the sound output is missing"
echo "Default Output Device: Yes" > "$FAKE/sound"
touch "$FAKE/no-tools"
if prepares_app; then fail "it goes on without the tools"; fi
grep -q "The tools of the app could not be installed" "$folder/output" || fail "it does not say that the tools are missing"
mv "$mark" "$mark.away"
if prepares_app; then fail "it prepares an image without the mark"; fi
mv "$mark.away" "$mark"

echo "- The network counts as closed only if the same questions get an answer elsewhere"
printf '#!/bin/bash\n[[ ! -e "$FAKE/slow-ping6" ]] || exec sleep 20\ncat "$FAKE/answers"\nexit "$(cat "$FAKE/ping6-ends")"\n' > "$folder/bin/ping6"
chmod +x "$folder/bin/ping6"
echo 192.168.64.1 > "$FAKE/gateway"
silence() {
    rm -f "${FAKE:?}/no-internet" "${FAKE:?}/nc-fails" "${FAKE:?}/nc-public"
    echo "192.0.2.9 ping" > "$FAKE/answering"
    printf '\tinet6 fe80::1%%en0 prefixlen 64\n\tinet6 fd00::5 prefixlen 64\n' > "$FAKE/networks"
    # With its first lines, as macOS prints them.
    printf 'PING6(56=40+8+8 bytes) fe80::1%%en0 --> ff02::1%%en0\n16 bytes from fe80::1%%en0, icmp_seq=0 hlim=64 time=0.1 ms\n' > "$FAKE/answers"
    echo 0 > "$FAKE/ping6-ends"
}
silence
guest "${closed[@]}" || fail "a closed network counts as open"
# Tart gives a path without the folders of ping, route and shutdown.
env PATH=/bin:/usr/bin bash -c "$(sed -n 's/^export PATH=/PATH=/p' "$folder/scripts/guest.sh"); command -v ping && command -v route && command -v shutdown" > /dev/null ||
    fail "it does not find the programs of macOS"
printf '\tinet 192.168.64.5 netmask 0xffffff00\n' > "$FAKE/networks"
echo 2 > "$FAKE/ping6-ends"
guest "${closed[@]}" || fail "a closed network without IPv6 counts as open"
# Usage: open TEXT
open() {
    if guest "${closed[@]}"; then fail "it counts as closed, and should have said: $1"; fi
    grep -qF "$1" "$folder/output" || fail "it did not say: $1"
    ! grep -qE "192\.168\.|fe80::" "$folder/output" || fail "it printed an address: $1"
    silence
}
silence
# One address and one way at a time: the gateway, the router and the other address of the host.
for address in 192.168.64.1 192.168.77.1 192.168.77.7; do
    echo "$address ping" >> "$FAKE/answering"; open "something answers a ping"
    for port in 22 80; do
        echo "$address $port" >> "$FAKE/answering"; open "something answers at port $port"
        echo "$address $port refused" >> "$FAKE/answering"; open "something answers at port $port"
    done
done
touch "$FAKE/no-internet"; open "GitHub cannot be reached"
: > "$FAKE/answering"; open "A ping to the internet gets no answer"
echo 1 > "$FAKE/nc-public"; open "nc does not reach the internet"
touch "$FAKE/nc-fails"; open "The try at port 22 did not work, so nothing is proven: something else"
printf '16 bytes from fe80::2%%en0, icmp_seq=0 hlim=64 time=0.1 ms\n' >> "$FAKE/answers"; open "with IPv6"
: > "$FAKE/answers"; open "does not even answer itself"
touch "$FAKE/slow-ping6"; started=$SECONDS; open "The ping with IPv6 did not work"
((SECONDS - started < 10)) || fail "the ping with IPv6 has no limit"
mv "$FAKE/slow-ping6" "$FAKE/fast-ping6"
echo 2 > "$FAKE/ping6-ends"; open "The ping with IPv6 did not work"
# This stand-in works for the internet, and fails at home.
printf '#!/bin/bash\n[[ "${*: -1}" == 192.0.2.9 ]] || exit 68\n' > "$folder/bin/ping"
open "The ping to the host or the home network did not work, so nothing is proven: 68"

echo "The virtual Mac is started, closed off and removed as it should be, with stand-ins"
