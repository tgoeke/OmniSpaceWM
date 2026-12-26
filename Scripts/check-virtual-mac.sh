#!/bin/bash
# Tries virtual-mac.sh with stand-ins for GitHub, Tart and Softnet, in a throwaway folder.
# No virtual Mac, no network, and nothing of this Mac changes. Only a real run shows what the real ones do.
set -euo pipefail
cd "$(dirname "$0")/.."
folder="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${folder:?}"' EXIT
export FAKE="$folder/fake" VIRTUAL_MAC_FOLDER="$folder/drive/OmniSpaceWM-virtual-macs" VIRTUAL_MAC_SOFTNET="$folder/rights/softnet"
export VIRTUAL_MAC_REPOSITORY=owner/tools VIRTUAL_MAC_FREE_SPACE=1 VIRTUAL_MAC_PAUSE=1s VIRTUAL_MAC_REMOVE_PAUSE=1s \
    VIRTUAL_MAC_REMOVE_TRIES=3 VIRTUAL_MAC_PICKUP_LIMIT=20s VIRTUAL_MAC_START_LIMIT=20s VIRTUAL_MAC_ANSWER_LIMIT=20s
# The developer could have set these.
unset VIRTUAL_MAC_LABEL VIRTUAL_MAC_BLOCK VIRTUAL_MAC_SOURCE VIRTUAL_MAC_CPUS VIRTUAL_MAC_MEMORY VIRTUAL_MAC_DNS VIRTUAL_MAC_RUNNER \
    VIRTUAL_MAC_WEB_LIMIT VIRTUAL_MAC_PROBE_LIMIT VIRTUAL_MAC_PORTS VIRTUAL_MAC_PUBLIC VIRTUAL_MAC_DIGEST VIRTUAL_MAC_COPY_LIMIT VIRTUAL_MAC_JOB_LIMIT VIRTUAL_MAC_RESULT_LIMIT VIRTUAL_MAC_NETWORK_LIMIT VIRTUAL_MAC_STOP_LIMIT VIRTUAL_MAC_PREPARE_LIMIT VIRTUAL_MAC_PART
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
case "$method ${url%%\?*}" in
    "GET $base/actions/runs")
        # Another run can come while the virtual Mac starts.
        [[ ! -e "$FAKE/later" || ! -e "$FAKE/started" ]] || cp "$FAKE/later" "$FAKE/github"
        status="${url#*status=}"
        jq --arg status "${status%%&*}" '{workflow_runs: [.runs[] | select(.status == $status)]}' "$FAKE/github" ;;
    "GET $base/actions/runs/"*/jobs) run="${url%/jobs*}"; jq --argjson run "${run##*/}" '{jobs: [.jobs[] | select(.run_id == $run)]}' "$FAKE/github" ;;
    "GET $base/actions/runs/"*) jq --argjson run "${url##*/}" '.runs[] | select(.id == $run)' "$FAKE/github" ;;
    "GET $base/actions/jobs/"*) jq --argjson job "${url##*/}" '.jobs[] | select(.id == $job)' "$FAKE/github" ;;
    "GET $base/compare/ospark..."*) jq -n --arg place "$(cat "$FAKE/place")" '{status: $place}' ;;
    "GET $base/actions/runners") jq '{runners}' "$FAKE/github" ;;
    "POST $base/actions/runners/generate-jitconfig")
        [[ $input == yes ]]
        cat > "$FAKE/asked"
        change --slurpfile new "$FAKE/asked" '.runners += [{id: 23, name: $new[0].name}]'
        # The answer can get lost after GitHub made the runner.
        [[ ! -e "$FAKE/no-answer" ]] || exit 1
        jq -n '{runner: {id: 23}, encoded_jit_config: env.SECRET}' ;;
    "DELETE $base/actions/runners/23")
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
# A virtual Mac runs while its file `running` says yes.
runs() { [[ "$(cat "$vms/$name/running" 2> /dev/null)" == yes ]]; }
change() { jq "$@" "$FAKE/github" > "$FAKE/github.new"; mv "$FAKE/github.new" "$FAKE/github"; }
case "$command" in
    list) jq -n --arg name "$(cat "$FAKE/downloaded" 2> /dev/null || true)" '[{Name: $name}]' ;;
    clone)
        [[ "$1" == ghcr.io/* || -d "$vms/$1" ]]
        mkdir "$vms/$2"
        [[ ! -e "$FAKE/half-copy" ]] || exit 1
        echo "copy" > "$vms/$2/disk" ;;
    fqn) echo "${1%:*}@$(cat "$FAKE/digest")" ;;
    set) ;;
    run)
        command -v softnet > "$FAKE/softnet" || true
        [[ ! -e "$FAKE/no-start" ]] || { echo "the reason of Tart"; exit 1; }
        echo yes > "$vms/$name/running"
        touch "$FAKE/started"
        # Until it is stopped or deleted, but not forever.
        for ((i = 0; i < 600; i++)); do runs || exit "$(cat "$FAKE/ends" 2> /dev/null || echo 0)"; sleep 0.1; done ;;
    exec)
        shift
        runs
        [[ "$1" != /usr/bin/true ]] || exit 0
        if [[ "$3" == cat* ]]; then cat > "$vms/$name/script"; exit; fi
        [[ "$4" == guest ]]
        case "$5" in
            take) cat >> "$FAKE/received-runner" ;;
            prepare) echo "changed" >> "$vms/$name/disk"; exit "$(cat "$FAKE/prepares" 2> /dev/null || echo 0)" ;;
            shutdown) echo no > "$vms/$name/running" ;;
            closed) [[ ! -e "$FAKE/open" ]] ;;
            run)
                IFS= read -r registration
                printf '%s' "$registration" > "$FAKE/received"
                [[ ! -e "$FAKE/never" ]] || exec sleep 5
                change --arg name "$name" --argjson run "$7" '(.jobs[] | select(.run_id == $run)) |= (.status = "in_progress" | .runner_name = $name)'
                touch "$FAKE/working"
                if [[ -e "$FAKE/hang" ]]; then
                    for ((i = 0; i < 600; i++)); do runs || exit 1; sleep 0.1; done
                    exit 1
                fi
                # GitHub removes the runner after its job.
                change --arg end "$(cat "$FAKE/conclusion")" --argjson run "$7" '(.jobs[] | select(.run_id == $run)) |= (.status = "completed" | .conclusion = $end) | .runners = []' ;;
        esac ;;
    stop) runs; echo no > "$vms/$name/running" ;;
    delete) ! runs || exit 1; rm -rf "${vms:?}/${name:?}" ;;
    rename) mv "$vms/$1" "$vms/$2" ;;
    *) exit 1 ;;
esac
TART

# Everything belongs to root here, except for the path in this file.
printf '#!/bin/bash\n[[ "$3" != "$(cat "$FAKE/loose" 2> /dev/null)" ]] || { cat "$FAKE/loose-rights"; exit; }\necho "0 755"\n' > "$folder/bin/stat"
printf '#!/bin/bash\nprintf "gateway: 192.0.2.1\\ninterface: en0\\n"\n' > "$folder/bin/route"
printf '#!/bin/bash\necho 192.0.2.7\n' > "$folder/bin/ipconfig"
chmod +x "$folder/bin/"* "$drive/tools/tart.app/Contents/MacOS/tart"
echo "stand-in" > "$VIRTUAL_MAC_SOFTNET"
chmod 4755 "$VIRTUAL_MAC_SOFTNET"
sum="$(shasum -a 256 < "$VIRTUAL_MAC_SOFTNET" | cut -d ' ' -f 1)"
sed -e "s|/usr/bin/stat |$folder/bin/stat |; s|/sbin/route |$folder/bin/route |g; s|/usr/sbin/ipconfig |$folder/bin/ipconfig |" \
    -e "s|^softnet_checksum=.*|softnet_checksum=$sum|" Scripts/virtual-mac.sh > "$folder/scripts/virtual-mac.sh"
[[ "$(diff Scripts/virtual-mac.sh "$folder/scripts/virtual-mac.sh" | grep -c '^>')" == 4 ]] || fail "not every stand-in is in its place"
cp Scripts/virtual-mac-guest.sh "$folder/scripts/"
chmod +x "$folder/scripts/"*
export PATH="$folder/bin:$PATH"
script="$folder/scripts/virtual-mac.sh"
commit=0123456789012345678901234567890123456789

# A push by the owner that waits, and a release that waits for a Mac of GitHub.
reset() {
    rm -rf "${FAKE:?}"
    mkdir "$FAKE"
    jq -n --arg commit "$commit" '
        def run($id): {id: $id, status: "queued", event: "push", path: ".github/workflows/check.yml", head_branch: "ospark", head_sha: $commit,
            repository: {full_name: "owner/tools", owner: {login: "owner"}}, head_repository: {full_name: "owner/tools"},
            actor: {login: "owner"}, triggering_actor: {login: "owner"}};
        def job($id; $run; $labels): {id: $id, run_id: $run, status: "queued", conclusion: null, runner_name: null, labels: $labels};
        {runs: [run(100), run(200)], jobs: [job(1001; 100; ["ospark-virtual-mac"]), job(2001; 200; ["xcode-27"])], runners: []}' > "$FAKE/github"
    echo behind > "$FAKE/place"
    echo success > "$FAKE/conclusion"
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

echo "- One waiting push of the owner gets one virtual Mac, which is deleted"
reset
"$script" check > "$folder/output" 2>&1 || fail "a good run failed"
nothing_left "passed"
grep -q "The check passed: https://github.com/owner/tools/actions/runs/100" "$folder/output" || fail "it does not name the run"
[[ "$(< "$FAKE/received")" == "$SECRET" ]] || fail "the registration did not arrive"
! grep -qF "$SECRET" "$FAKE/calls" "$folder/output" || fail "the registration was in a command or the output"
[[ "$(jq -c '[.labels, .runner_group_id, (.name | test("^ospark-check-100-[0-9a-f]{8}$"))]' "$FAKE/asked")" == '[["ospark-virtual-mac"],1,true]' ]] || fail "another runner: $(< "$FAKE/asked")"
[[ "$(grep -c generate-jitconfig "$FAKE/calls")" == 1 ]] || fail "more than one registration"
started="$(grep "^tart run" "$FAKE/calls")"
for option in --no-graphics --no-clipboard "--net-softnet " --net-softnet-block=@host, 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10; do
    [[ "$started " == *"$option"* ]] || fail "the virtual Mac started without $option"
done
[[ "$started" != *--dir* && "$started" != *--disk* && "$started" != *allow* && "$started" != *expose* ]] || fail "the virtual Mac got more: $started"
[[ "$(< "$FAKE/softnet")" == "$VIRTUAL_MAC_SOFTNET" ]] || fail "Tart finds another Softnet: $(< "$FAKE/softnet")"
[[ "$(grep -n -m 1 " closed " "$FAKE/calls" | cut -d : -f 1)" -lt "$(grep -n -m 1 generate-jitconfig "$FAKE/calls" | cut -d : -f 1)" ]] || fail "it registered before the network was tried"
! grep -q "192\.0\.2\." "$folder/output" || fail "it printed an address of the home network"

echo "- A failure, a lost answer or a virtual Mac that does not start leaves nothing"
# Usage: fails TEXT
fails() {
    if "$script" check > "$folder/output" 2>&1 < /dev/null; then fail "it counts as passed: $1"; fi
    grep -qF "$1" "$folder/output" || fail "it did not say: $1"
    nothing_left "$1"
}
reset; echo failure > "$FAKE/conclusion"; fails "The check did not pass: failure"
reset; touch "$FAKE/no-answer"; fails "GitHub did not register the runner"
reset; touch "$FAKE/half-copy"; fails "The image could not be copied"
reset; touch "$FAKE/no-start"; fails "the reason of Tart"
reset; touch "$FAKE/never"; VIRTUAL_MAC_PICKUP_LIMIT=2s fails "did not give the job to the virtual Mac in time"
[[ "$(jq -r '.jobs[0].status' "$FAKE/github")" == queued ]] || fail "a run that nobody took was cancelled"
reset; touch "$FAKE/open"; fails "The network of the virtual Mac is not as it should be"
! grep -q generate-jitconfig "$FAKE/calls" || fail "it registered with an open network"
reset; jq '.runs += [.runs[0] + {id: 300}] | .jobs += [.jobs[0] + {id: 3001, run_id: 300}]' "$FAKE/github" > "$FAKE/later"; fails "More than one job could take this runner"
! grep -q generate-jitconfig "$FAKE/calls" || fail "it registered although another run waits"

echo "- Only a push of the owner to ospark gets in"
# Usage: refused CHANGE TEXT
refused() { reset; change "$1"; refuses "$2"; }
refused '.runs[0].event = "pull_request"' "it was not started by a push"
refused '.runs[0].event = "workflow_dispatch"' "it was not started by a push"
refused '.runs[0].path = ".github/workflows/other.yml"' "it is another workflow"
refused '.runs[0].head_repository.full_name = "stranger/tools"' "it comes from another repository"
refused '.runs[0].head_repository = null' "it comes from another repository"
refused '.runs[0].head_branch = "other"' "it is for another branch"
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

echo "- Without a closed network, enough space, the drive or the image, nothing starts"
reset
VIRTUAL_MAC_SOFTNET="$folder/rights/none/softnet" refuses "Softnet is not installed"
chmod 755 "$VIRTUAL_MAC_SOFTNET"; refuses "Softnet does not have its rights"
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
for name in FREE_SPACE CPUS REMOVE_TRIES; do (export "VIRTUAL_MAC_$name=0"; refuses "VIRTUAL_MAC_$name must be a number"); done
VIRTUAL_MAC_PORTS="22 x" refuses "VIRTUAL_MAC_PORTS must be numbers"
VIRTUAL_MAC_PUBLIC=router refuses "VIRTUAL_MAC_PUBLIC must be an address"
for name in ANSWER_LIMIT JOB_LIMIT PROBE_LIMIT PAUSE; do (export "VIRTUAL_MAC_$name=0s"; refuses "VIRTUAL_MAC_$name must be like 30m"); done
VIRTUAL_MAC_LABEL=xcode-27 refuses "VIRTUAL_MAC_LABEL must"
VIRTUAL_MAC_FOLDER="$folder/unplugged/OmniSpaceWM-virtual-macs" refuses "Is the drive connected?"
VIRTUAL_MAC_FOLDER="$folder/drive" refuses "must be a full path that ends with OmniSpaceWM-virtual-macs"
mkdir "$folder/link"
ln -s "$drive" "$folder/link/OmniSpaceWM-virtual-macs"
VIRTUAL_MAC_FOLDER="$folder/link/OmniSpaceWM-virtual-macs" refuses "is a link"
mv "$vms/ospark-base" "$folder/base"
if "$script" check > "$folder/output" 2>&1; then fail "it runs without an image"; fi
grep -q "There is no prepared image" "$folder/output" || fail "it does not say that the image is missing"
mv "$folder/base" "$vms/ospark-base"

echo "- A run that is stopped halfway leaves nothing, and one that is killed is cleaned up by the next start"
# Usage: start_until FILE   In the background, until the stand-in made the file. perl turns Ctrl-C on again.
start_until() {
    perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' "$script" check > "$folder/output" 2>&1 < /dev/null &
    running=$!
    for ((i = 0; i < 200; i++)); do [[ ! -e "$FAKE/$1" ]] || return 0; sleep 0.1; done
    fail "it did not get as far as: $1"
}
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

reset
touch "$FAKE/hang"
start_until working
refuses "Another run uses the virtual Mac now"
kill -9 "$running"
wait "$running" 2> /dev/null || true
left="$(ls "$drive/copies")"
[[ "$left" =~ ^ospark-check-100-[0-9a-f]{8}$ && -e "$vms/$left" ]] || fail "nothing was left of the killed run: $left"
# With the pattern, but nobody wrote it down.
other="$vms/ospark-check-7-01234567"
mkdir "$other"
# Also without Softnet.
VIRTUAL_MAC_SOFTNET="$folder/rights/none/softnet" "$script" clean > "$folder/output" 2>&1 || fail "the clean-up failed"
grep -q "An earlier run ended without cleaning up: $left" "$folder/output" || fail "it did not name what was left"
grep -q "Not deleted, because no run wrote it down: ospark-check-7-01234567" "$folder/output" || fail "it did not name the other one"
[[ -d "$other" ]] || fail "it deleted one that nobody wrote down"
rmdir "${other:?}"
nothing_left "killed"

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
mv "$vms" "$folder/vms"
ln -s "$folder/vms" "$vms"
refuses "is a link, so nothing was changed" clean
unlink "$vms"
mv "$folder/vms" "$vms"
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
echo ghcr.io/cirruslabs/macos-golden-gate-xcode:27.3 > "$FAKE/downloaded"
sed -nE 's/^source_digest=.*-(sha256:[0-9a-f]+)}"$/\1/p' Scripts/virtual-mac.sh > "$FAKE/digest"
[[ -s "$FAKE/digest" ]] || fail "the script has no digest"
if VIRTUAL_MAC_RUNNER_CHECKSUM="$sum" prepare; then fail "it takes a runner with another checksum"; fi
grep -q "another checksum" "$folder/output" || fail "it does not name the checksum"
echo "sha256:$sum" > "$FAKE/digest"
if prepare; then fail "it takes another image with the same name"; fi
grep -q "is not the image that was checked" "$folder/output" || fail "it does not say that the image is another one"
! grep -q "tart clone" "$FAKE/calls" || fail "it copied before it checked"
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
[[ -z "$(ls "$drive/copies")" ]] || fail "a note is left"
cmp "$archive" "$FAKE/received-runner" || fail "the runner did not arrive in one piece"
[[ "$(grep -c " guest take" "$FAKE/calls")" == 3 ]] || fail "the runner was not sent in parts"
started="$(grep "^tart run" "$FAKE/calls" | tail -1)"
[[ "$started" =~ \ --net-fd=[0-9]+$ && "$started" != *softnet* && "$started" == *--no-graphics* ]] || fail "it prepares with a network: $started"
mv "$vms/ospark-base" "$folder/prepared"
mv "$folder/base" "$vms/ospark-base"
nothing_left "prepared"

echo "- The script for the inside refuses on a real Mac, and lets no other job in"
printf '#!/bin/bash\ncat "$FAKE/virtual"\n' > "$folder/bin/sysctl"
chmod +x "$folder/bin/sysctl"
mark="$folder/mark"
sed "s|/usr/sbin/sysctl |$folder/bin/sysctl |; s|^mark=.*|mark='$mark'|" Scripts/virtual-mac-guest.sh > "$folder/scripts/guest.sh"
[[ "$(diff Scripts/virtual-mac-guest.sh "$folder/scripts/guest.sh" | grep -c '^>')" == 2 ]] || fail "not every stand-in is in its place"
export HOME="$folder/home"
mkdir -p "$HOME/ospark-runner"
cat > "$HOME/ospark-runner/run.sh" <<'RUNNER'
#!/bin/bash
printf '%s' "$ACTIONS_RUNNER_INPUT_JITCONFIG" > "$FAKE/received"
[[ $# == 0 ]] && exec bash -e "$ACTIONS_RUNNER_HOOK_JOB_STARTED"
RUNNER
chmod +x "$HOME/ospark-runner/run.sh"
touch "$mark"
guest() { bash "$folder/scripts/guest.sh" "$@" > "$folder/output" 2>&1; }
echo 0 > "$FAKE/virtual"
for command in take "prepare x" shutdown "closed 1 1 1 22 192.0.2.9 192.0.2.1" "run owner/tools 100 $commit ospark"; do
    if guest $command < /dev/null; then fail "it runs on a real Mac: $command"; fi
    grep -q "only for inside the virtual Mac" "$folder/output" || fail "it does not say why: $command"
done
echo 1 > "$FAKE/virtual"
export GITHUB_REPOSITORY=owner/tools GITHUB_RUN_ID=100 GITHUB_SHA="$commit" GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/ospark
job=(run owner/tools 100 "$commit" ospark)
guest "${job[@]}" <<< "$SECRET" || fail "the right job is refused"
[[ "$(< "$FAKE/received")" == "$SECRET" ]] || fail "the runner did not get the registration"
! grep -qF "$SECRET" "$folder/output" || fail "the registration was printed"
for wrong in GITHUB_REPOSITORY=stranger/tools GITHUB_RUN_ID=101 GITHUB_SHA=1 GITHUB_EVENT_NAME=pull_request GITHUB_REF=refs/tags/ospark; do
    if (export "${wrong?}"; guest "${job[@]}" <<< "$SECRET"); then fail "another job gets in: $wrong"; fi
    grep -q "started for another run" "$folder/output" || fail "it does not say why: $wrong"
done
if guest "${job[@]}" < /dev/null; then fail "it starts without a registration"; fi
unlink "$mark"
if guest "${job[@]}" <<< "$SECRET"; then fail "it starts in an image without the mark"; fi
grep -q "was not prepared" "$folder/output" || fail "it does not say why"

echo "- The network counts as closed only if the same questions get an answer elsewhere"
# Home is 192.0.2.1 and .7, and the internet .9. Each stand-in answers as macOS does.
printf '#!/bin/bash\necho "gateway: 192.0.2.1"; echo "interface: en0"\n' > "$folder/bin/route"
printf '#!/bin/bash\n[[ ! -e "$FAKE/no-internet" ]]\n' > "$folder/bin/curl"
printf '#!/bin/bash\n[[ "${*: -1}" == 192.0.2.9 ]] || exit "$(cat "$FAKE/ping-home")"\nexit "$(cat "$FAKE/ping-public")"\n' > "$folder/bin/ping"
printf '#!/bin/bash\n[[ "$*" != *api.github.com* ]] || exit "$(cat "$FAKE/nc-public")"\n[[ "${*: -1}" == 80 ]] && { cat "$FAKE/nc-home"; ! grep -q failed "$FAKE/nc-home"; exit; } || { echo "nc: connectx to x port 22 (tcp) failed: Operation timed out"; exit 1; }\n' > "$folder/bin/nc"
printf '#!/bin/bash\ncat "$FAKE/own"\n' > "$folder/bin/ifconfig"
printf '#!/bin/bash\ncat "$FAKE/answers"\n' > "$folder/bin/ping6"
chmod +x "$folder/bin/"*
silent() {
    rm -f "${FAKE:?}/no-internet"
    echo 2 > "$FAKE/ping-home"
    echo 0 | tee "$FAKE/ping-public" > "$FAKE/nc-public"
    echo "nc: connectx to 192.0.2.1 port 80 (tcp) failed: Operation timed out" > "$FAKE/nc-home"
    echo "inet6 fe80::1%en0 prefixlen 64" > "$FAKE/own"
    echo "16 bytes from fe80::1%en0, icmp_seq=0 hlim=64 time=0.1 ms" > "$FAKE/answers"
}
closed=(closed 1 1 1 "22 80" 192.0.2.9 192.0.2.7)
silent
guest "${closed[@]}" || fail "a closed network counts as open"
# Tart gives a path without the folders of ping, route and shutdown.
env PATH=/bin:/usr/bin bash -c "$(sed -n 's/^export PATH=/PATH=/p' "$folder/scripts/guest.sh"); command -v ping && command -v route && command -v shutdown" > /dev/null ||
    fail "it does not find the programs of macOS"
: | tee "$FAKE/own" > "$FAKE/answers"
guest "${closed[@]}" || fail "a closed network without IPv6 counts as open"
# Usage: open FILE CONTENT TEXT
open() {
    silent
    echo "$2" > "$FAKE/$1"
    if guest "${closed[@]}"; then fail "it counts as closed: $1 $2"; fi
    grep -qF "$3" "$folder/output" || fail "it did not say: $3"
    ! grep -q "192\.0\.2\." "$folder/output" || fail "it printed an address: $1 $2"
}
open no-internet yes "GitHub cannot be reached"
open ping-home 0 "or ping did not work: 0"
open ping-home 68 "or ping did not work: 68"
open ping-public 2 "A ping to the internet gets no answer"
open nc-public 1 "nc does not reach the internet"
open nc-home "nc: connectx to 192.0.2.1 port 80 (tcp) failed: Connection refused" "at port 80, or nc did not work: Connection refused"
open nc-home "Connection to 192.0.2.1 port 80 [tcp/*] succeeded!" "at port 80, or nc did not work: it answers"
open nc-home "" "at port 80"
open answers "16 bytes from fe80::2%en0, icmp_seq=0 hlim=64 time=0.1 ms" "with IPv6"
open answers "" "does not even answer itself"

echo "The virtual Mac is started, closed off and removed as it should be, with stand-ins"
