#!/bin/bash
# Tries the scripts of a release with a throwaway Git repository and stand-ins for GitHub and Apple.
# No key, no network, and nothing of this Mac changes. check-signing.sh tries the signing itself.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/plain-git.sh
folder="$(mktemp -d)"
trap 'rm -rf "${folder:?}"' EXIT
export GITHUB_REPOSITORY=owner/tools FAKE="$folder/github"

fail() {
    echo "FAILED: $1" >&2
    exit 1
}
# Usage: stops TEXT COMMAND   The command must fail and say the text.
stops() {
    local text="$1" output
    shift
    if output="$("$@" 2>&1 < /dev/null)"; then fail "it went on, and should have said: $text"; fi
    [[ "$output" == *"$text"* ]] || fail "it said: $output, and not: $text"
}

mkdir "$folder/bin" "$FAKE"
cp Scripts/stand-in-gh.sh "$folder/bin/gh"
chmod +x "$folder/bin/gh"
export PATH="$folder/bin:$PATH" GH_TOKEN=read
echo '[]' > "$FAKE/releases"

echo "- A tag is released only if it fits VERSION, the branch and the releases"
git init -q --bare "$folder/origin"
copy="$folder/copy"
git init -q "$copy"
mkdir "$copy/Scripts"
cp Scripts/check-release.sh Scripts/release-state.sh "$copy/Scripts/"
in_copy() {
    git -C "$copy" -c user.name=check -c user.email=check@example.invalid -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null "$@"
}
echo 1.2.3 > "$copy/VERSION"
in_copy add -A
in_copy commit -q -m first
in_copy remote add origin "$folder/origin"
in_copy push -q origin HEAD:refs/heads/ospark
good="$(git -C "$copy" rev-parse HEAD)"
echo "$good" > "$FAKE/tools-v1.2.3"
check=("$copy/Scripts/check-release.sh")
"${check[@]}" tools-v1.2.3 > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "a good tag was refused"; }
stops "VERSION says 1.2.3" "${check[@]}" tools-v1.2.4
for tag in tools-v1.2 v1.2.3 tools-v1.2.3-rc1 'tools-v1.2.3" or true' ""; do
    stops "must be like tools-v0.1.0" "${check[@]}" "$tag"
done
in_copy commit -q --allow-empty -m "Not pushed"
git -C "$copy" rev-parse HEAD > "$FAKE/tools-v1.2.3"
stops "is not on the branch ospark" "${check[@]}" tools-v1.2.3
# The branch may have gone on since, but the tag may not have moved.
in_copy push -q origin HEAD:refs/heads/ospark
in_copy checkout -q --detach "$good"
stops "but this run is for ${good:0:9}" "${check[@]}" tools-v1.2.3
echo "$good" > "$FAKE/tools-v1.2.3"
"${check[@]}" tools-v1.2.3 > /dev/null || fail "an older commit of the branch was refused"
echo '[{"id": 1, "tag_name": "tools-v1.2.3", "name": "old", "draft": false}]' > "$FAKE/releases"
stops 'already has a release "old"' "${check[@]}" tools-v1.2.3
echo '[{"id": 1, "tag_name": "tools-v1.2.30", "name": "old", "draft": false}]' > "$FAKE/releases"
"${check[@]}" tools-v1.2.3 > /dev/null || fail "the release of another version counts"
echo "GET repos/owner/tools/releases?per_page=100" > "$FAKE/broken"
stops "could not be ruled out" "${check[@]}" tools-v1.2.3
tip="$(git -C "$folder/origin" rev-parse refs/heads/ospark)"
echo "GET repos/owner/tools/compare/$tip...$good" > "$FAKE/broken"
stops "did not confirm" "${check[@]}" tools-v1.2.3
rm "$FAKE/broken"
# The branch is gone, and a tag has its name.
git -C "$folder/origin" update-ref refs/tags/ospark "$tip"
git -C "$folder/origin" update-ref -d refs/heads/ospark
stops "did not say where the branch ospark is" "${check[@]}" tools-v1.2.3
git -C "$folder/origin" update-ref refs/heads/ospark "$tip"
git -C "$folder/origin" update-ref -d refs/tags/ospark

echo "- Only a commit whose newest check on the branch passed is released"
tested=(Scripts/check-tested.sh "$good")
# Usage: runs CHANGE...   One run that passed for each CHANGE, which is for jq. The numbers of the runs go up.
runs() {
    local change id=10
    for change in "$@"; do
        jq -n --arg sha "$good" --argjson id $((id++)) '{$id, head_sha: $sha, event: "push", head_branch: "ospark", status: "completed",
            run_started_at: "2026-01-01T00:00:\($id)Z", conclusion: "success", path: ".github/workflows/check.yml", head_repository: {full_name: "owner/tools"}} | '"$change"
    done | jq -s '{workflow_runs: .}' > "$FAKE/runs"
}
runs .
[[ "$("${tested[@]}")" == *"passed: run 10" ]] || fail "a commit that passed was refused"
# The order of the answer does not matter, only which run is the newest.
runs '.conclusion = "failure"' .
"${tested[@]}" > /dev/null || fail "an older failure counts"
jq '.workflow_runs |= reverse' "$FAKE/runs" > "$folder/runs" && mv "$folder/runs" "$FAKE/runs"
"${tested[@]}" > /dev/null || fail "an older failure counts in another order"
runs . '.conclusion = "failure"'
stops "did not pass: run 11" "${tested[@]}"
runs . '.conclusion = "failure" | .path += "@refs/heads/ospark"'
stops "did not pass: run 11" "${tested[@]}"
runs '.path += "@refs/heads/ospark"'
"${tested[@]}" > /dev/null || fail "the path with its branch is refused"
# A repeated run keeps its number.
runs '.conclusion = "failure" | .run_started_at = "2026-01-02T00:00:00Z"' .
stops "did not pass: run 10" "${tested[@]}"
for conclusion in failure cancelled skipped timed_out neutral action_required; do
    runs ".conclusion = \"$conclusion\""
    stops "did not pass" "${tested[@]}"
done
for status in queued in_progress waiting; do
    runs ".status = \"$status\" | .conclusion = null"
    stops "has not ended" "${tested[@]}"
done
runs
stops "was never checked" "${tested[@]}"
for change in '.head_sha = "1111111111111111111111111111111111111111"' '.event = "pull_request"' '.head_branch = "other"' \
    '.path = ".github/workflows/other.yml"' '.head_repository.full_name = "other/tools"' '.head_repository = null'; do
    runs "$change"
    stops "was never checked" "${tested[@]}"
done
runs .
stops "A commit has 40 characters" Scripts/check-tested.sh "${good:0:9}"
stops "A commit has 40 characters" Scripts/check-tested.sh ""
echo "GET repos/owner/tools/actions/workflows/check.yml/runs?head_sha=$good&event=push&branch=ospark&per_page=100" > "$FAKE/broken"
stops "did not say whether" "${tested[@]}"
rm "$FAKE/broken"

echo "- A draft has everything, and one that exists is never touched"
package="$folder/gather-windows-1.2.3.pkg"
echo "a package" > "$package"
sum="$(shasum -a 256 "$package" | cut -d ' ' -f 1)"
draft=(Scripts/draft-release.sh tools-v1.2.3 "$good" "$package" "$sum")
export GH_TOKEN=write
repair() {
    rm -f "${FAKE:?}/damage" "${FAKE:?}/broken" "${FAKE:?}/other" "${FAKE:?}/calls" "${FAKE:?}/moves" "${FAKE:?}/rewritten" "${FAKE:?}/untagged"
    rm -f "${FAKE:?}/publishes" "${FAKE:?}/publishes-late" "${FAKE:?}/publishes-last" "${FAKE:?}/lost-answer" "${FAKE:?}/exchanges" "${FAKE:?}/edits" "${FAKE:?}/removes"
    echo "$good" > "$FAKE/tools-v1.2.3"
}
reset() {
    repair
    echo "${1:-[]}" > "$FAKE/releases"
}
reset
"${draft[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "no draft was made"; }
one() { jq -r ".[0].$1" "$FAKE/releases"; }
[[ "$(jq length "$FAKE/releases")" == 1 && "$(one draft)" == true && "$(one prerelease)" == true && "$(one make_latest)" == false &&
    "$(one tag_name)" == tools-v1.2.3 && "$(one target_commitish)" == "$good" && "$(one name)" == "gather-windows 1.2.3" ]] || fail "another draft: $(cat "$FAKE/releases")"
body="$(one body)"
[[ "$body" == *"$sum"* && "$body" == *"$good"* && "$body" != *"{{"* ]] || fail "the notes lack something: $body"
cmp "$package" "$FAKE/asset"
[[ "$(< "$FAKE/asset-name")" == gather-windows-1.2.3.pkg ]] || fail "the file has another name"
# Another file in its place, after its checksum was taken.
reset
cp "$package" "$folder/right"
echo "$package" > "$FAKE/exchanges"
"${draft[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "the package that was checked is not uploaded"; }
cmp "$folder/right" "$FAKE/asset"
cp "$folder/right" "$package"

for kind in true false; do
    reset "[{\"id\": 1, \"tag_name\": \"tools-v1.2.3\", \"name\": \"old\", \"draft\": $kind}]"
    cp "$FAKE/releases" "$folder/before"
    stops "already has a" "${draft[@]}"
    cmp "$FAKE/releases" "$folder/before"
    ! grep -v ^GET "$FAKE/calls" || fail "it changed something"
done
reset
stops "is not the one that was signed" Scripts/draft-release.sh tools-v1.2.3 "$good" "$package" "x$sum"
echo "$good" > "$FAKE/tools-v1.2.4"
stops "and not gather-windows-1.2.4.pkg" Scripts/draft-release.sh tools-v1.2.4 "$good" "$package" "$sum"
stops "but this run is for 000000000" Scripts/draft-release.sh tools-v1.2.3 000000000000 "$package" "$sum"
[[ "$(< "$FAKE/releases")" == "[]" ]] || fail "it made a draft of the wrong thing"

# Whatever fails later, the draft is named so that nobody publishes it, and the next run stops at it.
unfinished() {
    stops "$1" "${draft[@]}"
    [[ "$(one name)" == UNFINISHED* && "$(one draft)" == true && "$(one prerelease)" == true ]] || fail "$1: the draft does not look unfinished"
    repair
    stops "already has a" "${draft[@]}"
}
echo "POST https://uploads.example/assets?name=gather-windows-1.2.3.pkg" > "$FAKE/broken"
unfinished "was not uploaded"
reset
echo more > "$FAKE/damage"
unfinished "GitHub has another file"
reset
touch "$FAKE/other"
unfinished "something else made one meanwhile"
reset
touch "$FAKE/moves"
unfinished "The tag or the branch changed"
reset
touch "$FAKE/rewritten"
unfinished "is not on the branch ospark"
reset
echo "PATCH repos/owner/tools/releases/1" > "$FAKE/broken"
unfinished "The notes were not added"
reset
touch "$FAKE/untagged"
stops "does not have the tag tools-v1.2.3. Delete it" "${draft[@]}"
# Published before or after the upload. Nothing more is sent. In between, only GitHub can refuse the file: the releases of
# our repository cannot be changed once they are published.
reset
touch "$FAKE/publishes"
stops "is not a draft any more" "${draft[@]}"
! grep -E 'uploads|PATCH' "$FAKE/calls" || fail "it changed a published release"
reset
touch "$FAKE/publishes-late"
stops "is not a draft any more" "${draft[@]}"
! grep PATCH "$FAKE/calls" || fail "it changed a published release"
# Just before the last request, which GitHub then refuses.
reset
touch "$FAKE/publishes-last"
stops "is not a draft any more" "${draft[@]}"
# Somebody deletes the package from the draft.
reset
touch "$FAKE/removes"
stops "does not have exactly the uploaded package" "${draft[@]}"
# The last answer of GitHub gets lost, but the draft is finished.
reset
touch "$FAKE/lost-answer"
"${draft[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "a finished draft counts as unfinished"; }
grep -qF "https://example/draft" "$folder/output" || fail "it does not name the finished draft"
# The last request gets lost, and somebody changes the draft: only the title, or everything except one thing.
wanted="$(jq -c '.[0] | {tag_name, target_commitish, name, body, draft, prerelease}' "$FAKE/releases")"
for change in '{name}' '.name = "gather-windows 1.2.3 "' '.body += "more"' '.prerelease = false' '.tag_name += "0"' \
    '.assets = []' '.assets = [{id: 8, name: "gather-windows-1.2.3.pkg"}]' '.assets = [{id: 7, name: "other.pkg"}]'; do
    reset
    jq "$change" <<< "$wanted" > "$FAKE/edits"
    stops "Delete it, then start again" "${draft[@]}"
done
reset
echo "$wanted" > "$FAKE/edits"
"${draft[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "a draft that has everything counts as unfinished"; }
reset
echo always > "$FAKE/lost-answer"
stops "did not say whether the draft is finished" "${draft[@]}"

# With words of the key of the test, which must not count as that key.
canary="a secret line of the developer $$"
export UNRELATED_TOKEN="$canary"
echo "- Apple's answers, a wait that is too short and a cancelled run leave no key"
cat > "$folder/bin/notary" <<'NOTARY'
#!/bin/bash
echo "$*" >> "$FAKE/notary-calls"
# Only whether the key is there, by its name: the rest of the environment is that of the developer.
[[ -z "${NOTARY_KEY_P8+set}" ]] || echo "$1" >> "$FAKE/key-in-environment"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --key) cat "$2" > "$FAKE/key" ;;
        submit | wait | info | log) command="$1" ;;
    esac
    shift
done
id=01234567-89ab-cdef-0123-456789abcdef
case "$command" in
    submit) [[ ! -e "$FAKE/slow" ]] || exec sleep 60; echo "{\"id\": \"$id\"}" ;;
    wait) [[ ! -e "$FAKE/hang" ]] || { touch "$FAKE/waiting"; exec sleep 60; }
        [[ ! -e "$FAKE/final" ]] || { echo "{\"id\": \"$id\", \"status\": \"$(cat "$FAKE/final")\"}"; exit 0; }
        exit 1 ;;
    info)
        # A lost connection, as often as the file says.
        lost="$(cat "$FAKE/lost" 2> /dev/null || echo 0)"
        ((lost == 0)) || { echo $((lost - 1)) > "$FAKE/lost"; echo "The request timed out." >&2; exit 1; }
        echo "{\"id\": \"$id\", \"status\": \"$(cat "$FAKE/status")\"}" ;;
    log) echo '{"issues": [{"severity": "error", "path": "a.pkg", "message": "reason of Apple"}]}' ;;
esac
NOTARY
cat > "$folder/bin/staple" <<'STAPLE'
#!/bin/bash
[[ ! -e "$SIGNING_FOLDER/notary.p8" ]] || { echo "the key is still there"; exit 1; }
echo try >> "$FAKE/staple-calls"
[[ "$(($(wc -l < "$FAKE/staple-calls")))" -ge "$(cat "$FAKE/staple-needs")" ]]
STAPLE
chmod +x "$folder/bin/"*
export NOTARYTOOL="$folder/bin/notary" STAPLER="$folder/bin/staple" STAPLE_TRIES=3 STAPLE_PAUSE=1s NOTARY_PAUSE=1s
export SIGNING_FOLDER="$folder/signing-keys"
export NOTARY_KEY_P8="secret line 1
secret line 2" NOTARY_KEY_ID=ID NOTARY_ISSUER_ID=ISSUER
notarize=(Scripts/sign-package.sh notarize "$package")
no_key() { [[ ! -e "$SIGNING_FOLDER" ]] || fail "$1: the folder with the key is left"; }

echo 3 > "$FAKE/staple-needs"
echo Accepted > "$FAKE/status"
"${notarize[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "an accepted package failed"; }
no_key accepted
grep -q "Apple accepted it, but says: error: a.pkg: reason of Apple" "$folder/output" || fail "the remarks of Apple are missing"
[[ "$(< "$FAKE/key")" == "$NOTARY_KEY_P8" && "$(wc -l < "$FAKE/key")" -eq 2 ]] || fail "the key was not written as it is"
! grep -q "secret line" "$FAKE/notary-calls" "$folder/output" && [[ ! -e "$FAKE/key-in-environment" ]] ||
    fail "the key was in a command, its environment or the log"
grep -qE -- "--timeout (180[01]|179[0-9])s" "$FAKE/notary-calls" || fail "it does not wait 30 minutes by default"
rm "$FAKE/staple-calls"
echo 4 > "$FAKE/staple-needs"
stops "could not be attached" "${notarize[@]}"
no_key "not attached"
echo Invalid > "$FAKE/status"
stops "reason of Apple" "${notarize[@]}"
stops "did not accept the package: Invalid" "${notarize[@]}"
no_key refused
echo "In Progress" > "$FAKE/status"
stops "no result after 2s" env NOTARY_WAIT=2s "${notarize[@]}"
no_key "too short"
# A short network fault does not end the wait. One that lasts does, at the end of it.
echo Accepted > "$FAKE/status"
echo 3 > "$FAKE/staple-needs"
rm -f "${FAKE:?}/staple-calls"
echo 2 > "$FAKE/lost"
"${notarize[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "a lost connection ended the wait for Apple"; }
[[ "$(< "$FAKE/lost")" == 0 && "$(grep -c "Asking again" "$folder/output")" == 2 ]] || fail "it did not ask Apple again"
no_key "a lost connection"
echo 99 > "$FAKE/lost"
clock() { perl -MTime::HiRes=clock_gettime,CLOCK_MONOTONIC -e 'print int(1000 * clock_gettime(CLOCK_MONOTONIC))'; }
started="$(clock)"
stops "did not say what became of" env NOTARY_WAIT=4s "${notarize[@]}"
(($(clock) - started >= 4000)) || fail "it gave up before the wait was over"
no_key "no connection"
# The pause does not go past the end of the wait.
started="$(clock)"
stops "did not say what became of" env NOTARY_WAIT=2s NOTARY_PAUSE=30s "${notarize[@]}"
(($(clock) - started < 30000)) || fail "the pause went on after the wait was over"
# The result that the wait itself gives counts, also if the connection is lost right after it.
rm -f "${FAKE:?}/staple-calls"
lost="$(< "$FAKE/lost")"
echo Accepted > "$FAKE/final"
"${notarize[@]}" > "$folder/output" 2>&1 || { cat "$folder/output" >&2; fail "the result of the wait was not used"; }
[[ "$(< "$FAKE/lost")" == "$lost" ]] || fail "it asked again, although the wait gave the result"
echo Invalid > "$FAKE/final"
stops "did not accept the package: Invalid" "${notarize[@]}"
no_key "a result of the wait"
rm "$FAKE/final" "$FAKE/lost"
echo "In Progress" > "$FAKE/status"
for name in NOTARY_SUBMIT NOTARY_WAIT NOTARY_ANSWER NOTARY_PAUSE STAPLE_PAUSE SIGNING_LIMIT; do
    stops "$name must be like 30m" env "$name=long" "${notarize[@]}"
    stops "$name must be like 30m" env "$name=0s" "${notarize[@]}"
done
# Neither a slow upload nor a program that hangs after its wait can use up the time for deleting the key.
touch "$FAKE/slow"
stops "could not be sent to Apple in time" env NOTARY_SUBMIT=1s "${notarize[@]}"
no_key "a slow upload"
rm "$FAKE/slow"
touch "$FAKE/hang"
started=$SECONDS
stops "no result after 1s" env NOTARY_WAIT=1s NOTARY_ANSWER=1s "${notarize[@]}"
((SECONDS - started < 30)) || fail "a program that hangs is not stopped after its limit"
no_key "a wait that hangs"
stops "is missing" env NOTARY_KEY_P8= "${notarize[@]}"
touch "$FAKE/hang"
# As GitHub cancels a step. A script started with & would ignore the first signal, so perl turns it on again.
for signal in INT TERM; do
    rm -f "${FAKE:?}/waiting"
    perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' "${notarize[@]}" > "$folder/output" 2>&1 &
    script=$!
    for ((i = 0; i < 100; i++)); do [[ ! -e "$FAKE/waiting" ]] || break; sleep 0.1; done
    [[ -e "$FAKE/waiting" && -e "$SIGNING_FOLDER/notary.p8" ]] || fail "it does not wait for Apple"
    started=$SECONDS
    kill -$signal "$script"
    if wait "$script"; then fail "a cancelled run counts as passed"; fi
    ((SECONDS - started <= 5)) || fail "a cancelled run went on, and GitHub would have killed it"
    no_key "cancelled with $signal"
done
mkdir "$SIGNING_FOLDER"
touch "$SIGNING_FOLDER/notary.p8"
stops "exists already" "${notarize[@]}"
Scripts/sign-package.sh clean > /dev/null
no_key "after a killed run"
mkdir "$folder/mine"
stops "must be named signing-keys" env SIGNING_FOLDER="$folder/mine" Scripts/sign-package.sh clean
[[ -e "$folder/mine" ]] || fail "it deleted another folder"

! grep -rqF "$canary" "$folder" || fail "the environment of the developer was written to a file"
unset UNRELATED_TOKEN

echo "- The list of keychains changes only on a machine that is thrown away, and only if it could be read"
# Whatever the environment claims, no script may do these. Only check.yml does, and the script for the inside of the virtual
# Mac, which check-virtual-mac.sh tries with stand-ins.
! grep -rnE --exclude=check-release-scripts.sh --exclude=check-workflows.rb --exclude=check-gather-options.sh --exclude=virtual-mac-guest.sh \
    --exclude=check-virtual-mac.sh \
    '^[^#]*(sudo|add-trusted-cert|security (add-certificates|trust-settings-import|authorizationdb))' Scripts Makefile ||
    fail "a script changes what macOS trusts, or uses sudo"
source Scripts/keychain-list.sh
# This check also runs on GitHub's Macs and in our virtual Mac, so it pretends to be on each kind in turn.
pretended="$folder/pretended"
mkdir "$pretended"
cp -R Scripts VERSION "$pretended/"
question='/usr/sbin/sysctl -n kern.hv_vmm_present'
# Usage: pretend FILE   Reads a script, and writes FILE, which asks this check instead of macOS.
pretend() {
    sed -e "s|$question|cat '$folder/virtual'|" -e "s|mark=\".*\"|mark='$folder/mark'|" > "$1"
    [[ "$(grep -c -e "'$folder/virtual'" -e "'$folder/mark'" "$1")" == 2 ]] || fail "it does not pretend: $1"
}
pretend "$pretended/Scripts/throwaway-mac.sh" < Scripts/throwaway-mac.sh
# Usage: kind VIRTUAL MARK   VIRTUAL is the answer of macOS, and MARK is `mark` or `none`.
kind() {
    echo "$1" > "$folder/virtual"
    if [[ "$2" == mark ]]; then touch "$folder/mark"; else rm -f "${folder:?}/mark"; fi
}
# Both stop before they do anything, also if this check is broken: the package and the keys are missing.
signing="$pretended/Scripts/check-signing.sh" program=("$pretended/Scripts/sign-package.sh" program "$folder/none" "$folder/none.pkg")
as() { env -u NOTARYTOOL -u STAPLER GITHUB_JOB="${job:-check}" GITHUB_ACTIONS="$1" RUNNER_ENVIRONMENT="$2" "${@:3}"; }
allowed() {
    as "$1" "$2" "$pretended/Scripts/throwaway-mac.sh" "$3" || fail "refused: $*"
    stops "Run make check first" as "$1" "$2" "$signing" full "$3" "$folder/none" "$folder/none"
    stops "The certificates or their password are missing" as "$1" "$2" "${program[@]}" "$3"
}
refused() {
    stops "This Mac is not thrown away" as "$1" "$2" "$pretended/Scripts/throwaway-mac.sh" "$3"
    stops "full is only for" as "$1" "$2" "$signing" full "$3" "$folder/none" "$folder/none"
    stops "GitHub's own machine" as "$1" "$2" "${program[@]}" "$3"
    # The way of a release on the owner's Mac has a test too, and only there it goes without a person.
    [[ -z "$3" ]] || stops "This Mac is not thrown away" as "$1" "$2" "${program[0]}" sign-here "$folder/none" "$folder/none.pkg" 0 "$3" "$folder/none"
}
for place in "0 none" "0 mark" "1 none" "1 mark"; do
    kind $place
    # Three words say that it is GitHub's, but only macOS knows whether it is a real Mac.
    if [[ "$place" == "1 "* ]]; then allowed true github-hosted github-hosted; else refused true github-hosted github-hosted; fi
    refused "" github-hosted github-hosted
    refused true self-hosted github-hosted
    refused true github-hosted self-hosted
    refused "" self-hosted self-hosted
    refused true self-hosted ""
    if [[ "$place" == "1 mark" ]]; then allowed true self-hosted self-hosted; else refused true self-hosted self-hosted; fi
    # A release is never signed in our virtual Mac.
    job=sign stops "GitHub's own machine" as true self-hosted "${program[@]}" self-hosted
    # And no real Mac signs one, but GitHub's machine does.
    said="GitHub's own machine"
    [[ "$place" != "1 "* ]] || said="The certificates or their password are missing"
    job=sign stops "$said" as true github-hosted "${program[@]}" github-hosted
done
kind 0 mark
stops "kern.hv_vmm_present is 0, and the mark is there" as true self-hosted "$pretended/Scripts/throwaway-mac.sh" self-hosted
# The scripts themselves, unless this really is a virtual machine.
if [[ "$($question)" == 0 ]]; then
    for machine in self-hosted github-hosted; do
        stops "kern.hv_vmm_present is 0" as true $machine Scripts/throwaway-mac.sh $machine
        stops "full is only for" as true $machine Scripts/check-signing.sh full $machine "$folder/none" "$folder/none"
        stops "GitHub's own machine" as true $machine Scripts/sign-package.sh program "$folder/none" "$folder/none.pkg" $machine
    done
fi
mkdir "$folder/others"
touch "$folder/others/"{root,root-key,intermediate,leaf,Application,Installer,mine}
kind 1 none
stops "Run make check first" env GITHUB_ACTIONS=true RUNNER_ENVIRONMENT=github-hosted \
    "$signing" full github-hosted "$folder/others" "$folder/none"
[[ -e "$folder/others/mine" ]] || fail "it deleted a folder that it did not make"
stops "GitHub's own machine" env -u NOTARYTOOL -u STAPLER GITHUB_JOB=sign Scripts/sign-package.sh sign "$folder/none" "$folder/none.pkg"
# Usage: reads STATUS TEXT   With a stand-in for `security`.
reads() {
    (limited() { "$@"; }
    security() { printf '%s' "$text"; return "$status"; }
    status="$1" text="$2"
    read_keychains "$folder/list" || { echo "$problem"; exit 1; }
    printf '%s\n' ${keychains[@]+"${keychains[@]}"})
}
[[ "$(reads 0 $'    "/a/login.keychain-db"\n    "/b/with space.keychain-db"\n')" == $'/a/login.keychain-db\n/b/with space.keychain-db' ]] ||
    fail "it read another list"
stops "could not be read" reads 1 $'    "/a/login.keychain-db"\n'
stops "could not be read" reads 0 $'    "/a/login.keychain-db"\nerror\n'
stops "is empty" reads 0 ""

echo "- In the workflows, only the signing can reach the keys, only the draft can write, and no check is left out"
workflows() { /usr/bin/ruby -ryaml Scripts/check-workflows.rb "$1"; }
workflows .github/workflows
# Usage: broken FILE CHANGE TEXT   Each of these mistakes must be seen. CHANGE is for sed.
broken() {
    rm -rf "${folder:?}/workflows"
    cp -R .github/workflows "$folder/workflows"
    sed -i '' -E "$2" "$folder/workflows/$1.yml"
    ! cmp -s "$folder/workflows/$1.yml" ".github/workflows/$1.yml" || fail "nothing was broken: $3"
    stops "$3" workflows "$folder/workflows"
}
broken tools-release 's/NOTARY_PAUSE: 15s/NOTARY_PAUSE: 15sec/' "time"
broken tools-release 's/NOTARY_WAIT: 30m/NOTARY_WAIT: 40m/' "the step for Apple ends before the waits do"
broken tools-release 's/SIGNING_LIMIT: 45s/SIGNING_LIMIT: 50s/' "the signing step ends before its commands do"
broken tools-release 's/timeout-minutes: 101/timeout-minutes: 100/' "the job ends before its steps do"
broken tools-release 's/environment: release-signing/environment: release/' "does not wait for the approval"
broken tools-release 's/^  contents: read/  contents: write/' "the token can do more"
broken tools-release 's/TAG: .*/TAG: ${{ secrets.NOTARY_KEY_ID }}/' "names a secret"
broken tools-release 's/exec (.*) notarize/echo ${{ secrets.NOTARY_KEY_ID }}; \1 notarize/' "a secret is in a command"
broken tools-release 's/if: always\(\)/if: success()/' "not always deleted"
broken tools-release 's/if: always\(\) .*/if: always()/' "not always deleted"
broken tools-release 's/id: machine/id: other/' "not always deleted"
broken tools-release 's/(download-artifact@)[0-9a-f]+/\1v8/' "not fixed to a commit"
broken tools-release 's/cancel-in-progress: false/cancel-in-progress: true/' "could overlap"
for event in 'push:\n    tags: ["tools-v*"]' 'push:' 'schedule:\n    - cron: "0 0 * * *"' 'workflow_call:'; do
    broken tools-release "s/^  workflow_dispatch:/&\\n  $event/" "something else than a person"
    broken tools-release "s/^  workflow_dispatch:/  $event/" "something else than a person"
done
broken tools-release '/GITHUB_REF_TYPE/d' "can start on a branch"
broken tools-release '/GITHUB_REF_TYPE/s/exit 1/true/' "can start on a branch"
broken tools-release '/CHECKSUM  built/d' "the checksum of the built package is not checked before the signing"
broken tools-release '/^  sign:/,$s/^( +).*check-release.sh.*/\1true/' "the tag is not checked again"
broken tools-release '/^  sign:/,/^  draft:/s/^( +).*check-tested.sh.*/\1true/' "the check is not asked about again before the signing"
broken tools-release '/^  sign:/,/^  draft:/s/^( +)(.*check-tested.sh.*)/\1# \2/' "the check is not asked about again before the signing"
broken tools-release '/^  sign:/,/^  draft:/s/COMMIT: .*/COMMIT: ${{ github.event.before }}/' "the check is not asked about again before the signing"
broken tools-release '/^  draft:/,$s/run: .*check-tested.sh.*/run: true/' "the check is not asked about again before the draft"
broken tools-release '/^  build:/,/^  sign:/s/^( +).*check-release.sh.*/\1true/' "a step before the package is kept is missing"
broken tools-release '/^  build:/,/^  sign:/s/run: .*check-tested.sh.*/run: true/' "a step before the package is kept is missing"
broken tools-release '/check-package-contents.sh/d' "a step before the package is kept is missing"
broken tools-release 's/^( +)make package$/\1true/' "a step before the package is kept is missing"
broken tools-release '/name: Did the check/s/$/\n        if: false/' "a step of a release can be left out"
broken tools-release '/check-tested.sh/s/"\$COMMIT"/"$COMMIT" || true/' "another commit is asked about"
broken tools-release '/name: Did the check/,/run:/s/COMMIT: .*/COMMIT: ${{ github.event.before }}/' "another commit is asked about"
broken tools-release 's/^    shell: bash/    shell: sh/' "a failure before a pipe does not count"
broken tools-release '/check-tested.sh/s/$/\n        shell: sh {0}/' "a failure before a pipe does not count"
broken tools-release 's/ --not-started$//' "the release starts what it built"
broken tools-release 's/^( +)make package$/&\n\1make check/' "the release starts what it built"
broken tools-release 's/actions: read/actions: write/' "the token can do more"
broken tools-release 's/runs-on: xcode-27/runs-on: ${{ vars.CHECK_RUNNER }}/' "a job uses another machine"
broken tools-release 's/commit: .*steps.source.*/commit: ${{ steps.package.outputs.commit }}/' "the outputs come from other steps"
broken tools-release 's/id: source/id: other/' "not read right after the checkout"
broken tools-release '/CHECKSUM  \$package/d' "not kept right after it was looked at"
broken tools-release 's/retention-days: 7/retention-days: 1/' "kept longer"
broken tools-release '/compare-packages.sh/d' "is not compared with the built one"
broken tools-release '/check-signed-package.sh/d' "macOS is not asked"
# A command in a comment does not count, and neither does one that is only printed.
for comment in 's/\.\/Scripts/# &/' 's/\.\/Scripts/true # &/' 's/\.\/Scripts/true;# &/' 's/\.\/Scripts/echo &/' 's/\.\/Scripts/echo "a; &/'; do
    broken tools-release "/compare-packages.sh/$comment" "is not compared with the built one"
    broken tools-release "/check-signed-package.sh/$comment" "macOS is not asked"
    broken tools-release "/sign-package.sh clean/$comment" "the keys are not deleted"
    broken tools-release "/check-package-contents.sh/$comment" "a step before the package is kept is missing"
    broken check "/check-package-contents.sh/$comment" "the commands of the installation are in another order"
done
broken tools-release 's/ref: .*/ref: ospark/' "something else than the built commit"
broken tools-release 's|path: signed/.*|path: .|' "another file is uploaded"
broken tools-release 's/retention-days: 1/retention-days: 90/' "kept longer"
broken tools-release 's/SIGNING_PAUSE: 10s/SIGNING_PAUSE: 1m/' "the signing step ends before its commands do"
broken tools-release 's/TRUSTD_PAUSE: 2s/TRUSTD_PAUSE: 1m/' "the signing step ends before its commands do"
broken tools-release 's/STAPLE_TRIES: 5/&\n      PRODUCTSIGN: other/' "only for tests"
broken tools-release '/timeout-minutes: 3$/d' "has no time limit"
broken tools-release 's/steps.signed.outputs/steps.other.outputs/' "is not that of the signed package"
broken tools-release '/draft-release.sh/s/\.\/Scripts/echo &/' "the check is not asked about again before the draft"
swapped="$(sed -n 's/^ *\(.*check-signed-package.sh.*\)/\1/p' .github/workflows/tools-release.yml)"
broken tools-release "/check-signed-package.sh/d; s|^( +)(./Scripts/compare-packages.sh .*)|\\1$swapped; \\2|" "in another order"
broken tools-release 's/^    needs: \[build, sign\]/&\n    if: always()/' "go on after a failure"
broken check 's/(checkout@)[0-9a-f]+/\1v7/' "not fixed to a commit"
broken check 's/COMMIT: .*/COMMIT: ${{ secrets.NOTARY_KEY_ID }}/' "names a secret"
for event in workflow_dispatch pull_request pull_request_target; do
    broken check "s/^    branches: .*/&\\n  $event:/" "the checks start from something else"
done
broken check 's/^    branches: .*/&\n    tags: ["*"]/' "the checks start from something else"
broken check 's/^    branches: .*/    branches: [ospark]/' "the checks start from something else"
broken check 's/group: check-.*/group: check/' "a push could cancel the check of another branch"
broken check 's/cancel-in-progress: true/cancel-in-progress: false/' "or wait behind an older one"
broken check '/^concurrency:/,/cancel-in-progress/d' "or wait behind an older one"
broken check '/name: Install, update/s/$/\n        if: false/' "a check can be left out"
broken check '/name: Try the signing/s/$/\n        if: github.ref_type == '"'branch'"'/' "a check can be left out"
broken check 's/if: always\(\)/if: success()/' "a check can be left out"
broken check '/check-signing.sh/d' "a check is missing"
broken check 's/(check-signing.sh full .*)/\1 || true/' "a failed command does not count"
broken check 's/check-signing.sh full "\$MACHINE"/check-signing.sh/' "the signing is not tried in full"
broken tools-release 's/ "\$MACHINE"$//' "the signing does not know the machine"
for file in check tools-release; do
    broken $file '/name: Is this a machine/,/exit 1/s/== github-hosted/!= other/' "does not start with the question about the machine"
done
broken check 's|^( +)(./Scripts/check-package-contents.sh .*)|\1sudo installer -pkg "$package" -target /; \2|' "the commands of the installation are in another order"
broken check '/if sudo installer/d' "nothing checks that the installer stops"
broken check '/other)" == /d' "nothing checks that the installer stops"
broken check '/other)" == /s/\[\[/# &/' "nothing checks that the installer stops"
broken check '/other)" == /s/ \|\| fail .*//' "nothing checks that the installer stops"
broken check '/if sudo installer/s/if sudo/# &/' "nothing checks that the installer stops"
broken check '/if sudo installer/s/then fail .*; fi/then :; fi/' "nothing checks that the installer stops"
broken check '/other)" == /s/fail .*/:/' "nothing checks that the installer stops"
broken check '/throwaway-mac.sh.*Trust is/d' "the signing is not tried in full"
broken check '/throwaway-mac.sh.*Packages are/d' "something is installed before the question"
broken check 's/"\$virtual" == 1 \&\& "\$MACHINE" == g/"$MACHINE" == g/' "does not start with the question about the machine"
broken check "s/vars.CHECK_RUNNER \|\| 'xcode-27'/vars.CHECK_RUNNER/" "a job uses another machine"
broken tools-release 's/runs-on: macos-26-intel/runs-on: ${{ vars.CHECK_RUNNER }}/' "a job uses another machine"
broken tools-release 's|^( +)SIGNING_FOLDER: .*|&\n\1DEVELOPER_DIR: /Applications/Xcode_27.3.app|' "the signing asks for an Xcode of its own"
broken tools-release 's/runs-on: ubuntu-24.04/runs-on: ${{ vars.CHECK_RUNNER }}/' "a job uses another machine"
broken tools-release 's|/Applications/Xcode_[0-9.]+\.app|/Applications/Xcode_1.0.app|' "another Xcode than the check"
broken tools-release 's/!= "Xcode [0-9.]+"/!= "Xcode 1.0"/' "another Xcode than the check"
broken tools-release 's/runs-on: ubuntu-24.04/runs-on: ubuntu-latest/' "a job uses another machine"
broken tools-release 's/STAPLE_TRIES: 5/&\n      OTHER: ${{ vars.CHECK_RUNNER }}/' "something else names the virtual Mac"
broken check 's/id: source/id: other/' "not read right after the checkout"
broken check 's/^( +)make package$/\1true/' "not installed right after it was made"
broken check '/shasum -a 256 -c/d' "is not compared with the made one"
rm -rf "${folder:?}/workflows"
cp -R .github/workflows "$folder/workflows"
# The two whole steps change places, and nothing else.
/usr/bin/ruby -ryaml - "$folder/workflows/tools-release.yml" <<'SWAP'
file = YAML.load_file(ARGV[0])
steps = file["jobs"]["build"]["steps"]
look = steps.index { |step| step["name"] == "Is everything in the package as expected?" }
keep = steps.index { |step| step["uses"].to_s.start_with?("actions/upload-artifact@") }
abort("the steps are not there") unless look && keep == look + 1
steps[look], steps[keep] = steps[keep], steps[look]
File.write(ARGV[0], YAML.dump(file))
SWAP
stops "a step before the package is kept is missing, or in another order" workflows "$folder/workflows"
# Usage: another RUNS-ON TEXT   A workflow that nobody knows yet.
another() {
    rm -rf "${folder:?}/workflows"
    cp -R .github/workflows "$folder/workflows"
    printf 'name: Other\non: push\njobs:\n  other:\n    %s\n    steps: []\n' "$1" > "$folder/workflows/other.yml"
    stops "$2" workflows "$folder/workflows"
}
for runs_on in ospark-virtual-mac "[self-hosted, ospark-virtual-mac]" '${{ vars.CHECK_RUNNER }}'; do another "runs-on: $runs_on" "something else names the virtual Mac"; done
for runs_on in self-hosted "[macOS, ARM64]" '${{ vars.OTHER }}'; do another "runs-on: $runs_on" "other.yml uses a machine that is not known here"; done
another "uses: other/tools/.github/workflows/check.yml@main" "other.yml uses a machine that is not known here"
for name in canary ci draft-pr greetings release website; do
    rm -rf "${folder:?}/workflows"
    cp -R .github/workflows "$folder/workflows"
    echo "name: Other" > "$folder/workflows/$name.yml"
    stops "$name.yml: the original project uses this file name" workflows "$folder/workflows"
done
for line in "environment: release-signing" 'env: { KEY: "${{ secrets.NOTARY_KEY_P8 }}" }' "permissions: write-all"; do
    rm -rf "${folder:?}/workflows"
    cp -R .github/workflows "$folder/workflows"
    echo "$line" > "$folder/workflows/other.yml"
    stops "another workflow, other.yml" workflows "$folder/workflows"
done

# Usage: run_of FILE JOB KEY VALUE   The commands of a step.
run_of() { /usr/bin/ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["jobs"][ARGV[1]]["steps"].find { |step| step[ARGV[2]] == ARGV[3] }["run"]' ".github/workflows/$1.yml" "${@:2}"; }
run_of tools-release sign name "Is this a machine that GitHub throws away?" > "$folder/machine.sh"
MACHINE=github-hosted bash -e "$folder/machine.sh" || fail "it refuses GitHub's machine"
for machine in "" self-hosted; do stops "is not one of GitHub's: $machine" env MACHINE="$machine" bash -e "$folder/machine.sh"; done
run_of check check name "Is this a machine that is thrown away?" | pretend "$folder/machine.sh"
[[ "$(grep -h '^ *mark=' Scripts/throwaway-mac.sh .github/workflows/check.yml | tr -d ' ' | sort -u | wc -l)" -eq 1 ]] || fail "the workflow looks for another mark"
grep -qF "$(sed -n 's/^mark="\(.*\)"$/\1/p' Scripts/throwaway-mac.sh)\"" Tests/GitHubRunner/GitHubRunner.swift || fail "the tests look for another mark"
machine_step() { env MACHINE="$1" bash -eo pipefail "$folder/machine.sh"; }
for place in "0 none" "0 mark" "1 none" "1 mark"; do
    kind $place
    if [[ "$place" == "1 "* ]]; then
        machine_step github-hosted || fail "it refuses GitHub's machine"
    else
        stops "kern.hv_vmm_present is 0" machine_step github-hosted
    fi
    stops "This runner is not one of GitHub's" machine_step ""
    if [[ "$place" == "1 mark" ]]; then
        machine_step self-hosted || fail "it refuses the virtual Mac"
    else
        stops "This runner is not one of GitHub's" machine_step self-hosted
    fi
done

echo "- The last look for keys fails if a keychain is still listed, or if the list cannot be read"
mkdir "$folder/last"
printf '#!/bin/bash\necho "${LISTED:-}"\nexit "${BROKEN:-0}"\n' > "$folder/last/security"
chmod +x "$folder/last/security"
run_of tools-release sign name "Leave no key behind" > "$folder/last.sh"
last() { (export PATH="$folder/last:$PATH"; bash -eo pipefail "$folder/last.sh"); }
last > /dev/null || fail "it fails without a keychain"
LISTED=/x/signing-keys/signing.keychain-db stops "still listed" last
BROKEN=1 stops "could not be read" last

echo "- The commit of the push is the one that is tested, also behind an annotated tag"
in_copy tag --no-sign -a annotated -m "a tag"
source_step() { (cd "$copy" && GITHUB_SHA="$1" GITHUB_OUTPUT="$folder/step" bash -e "$folder/source.sh"); }
for job in "check check" "tools-release build"; do
    run_of $job id source > "$folder/source.sh"
    for pushed in "$good" "$(git -C "$copy" rev-parse annotated)"; do
        : > "$folder/step"
        source_step "$pushed" > /dev/null
        [[ "$(< "$folder/step")" == "commit=$good" ]] || fail "the step names: $(< "$folder/step")"
    done
    [[ "$(git -C "$copy" cat-file -t "$pushed")" == tag ]] || fail "the tag is not annotated"
    stops "was checked out" source_step "$(git -C "$copy" rev-parse refs/remotes/origin/ospark)"
done

echo "The scripts of a release work, and nothing was signed or sent"
