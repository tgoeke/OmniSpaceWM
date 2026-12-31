#!/bin/bash
# Tries release.sh, which makes a release on the owner's own Mac, with stand-ins for GitHub, Apple and the signing programs.
# It can reach no key: the scripts are copies that look for programs only among the stand-ins first, and they run in a
# sandbox of macOS without the real programs, the keychains, the service for them, and the network.
#
# TERMINAL_LIMIT   How long one try may take, in seconds. Default: 60
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/plain-git.sh
folder="$(mktemp -d)"
trap 'rm -rf "${folder:?}"' EXIT
export FAKE="$folder/github" GH_TOKEN=write TERMINAL_LIMIT="${TERMINAL_LIMIT:-60}"
export RELEASE_REPOSITORY=owner/tools GITHUB_REPOSITORY=other/repository
export NOTARY_PAUSE=1s STAPLE_PAUSE=1s STAPLE_TRIES=2 SIGNING_PAUSE=1s
unset GITHUB_ACTIONS GITHUB_JOB RUNNER_ENVIRONMENT SIGN_APPLICATION SIGN_INSTALLER SIGNING_LIMIT NOTARY_PROFILE NOTARY_WAIT NOTARY_ANSWER
unset SIGN_WITHOUT_TIMESTAMP CODESIGN PRODUCTSIGN NOTARYTOOL STAPLER

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

bin="$folder/bin"
mkdir "$bin" "$FAKE" "$folder/tmp" "$folder/home"
cp Scripts/stand-in-gh.sh "$bin/gh"
# Usage: stand_in NAME < SCRIPT
stand_in() { { echo '#!/bin/bash'; echo 'set -euo pipefail'; cat; } > "$bin/$1"; chmod +x "$bin/$1"; }
stand_in git <<'STAND_IN'
arguments=()
for one in "$@"; do
    [[ "$one" != https://github.com/owner/tools.git ]] || one="$FAKE/../origin"
    arguments+=("$one")
done
exec /usr/bin/git "${arguments[@]}"
STAND_IN
# So that everything temporary is in one place, which must be empty at the end.
stand_in mktemp <<'STAND_IN'
[[ "$*" == -d ]]
exec /usr/bin/mktemp -d "$FAKE/../tmp/XXXXXXXX"
STAND_IN
stand_in xcodebuild <<'STAND_IN'
printf '%s\nBuild version 1\n' "$(cat "$FAKE/xcode")"
STAND_IN
# Only what reads the names of certificates. Everything else is remembered as a mistake.
stand_in security <<'STAND_IN'
keychain=/stand-in/login.keychain-db
case "$*" in
    login-keychain) echo "    \"$keychain\""
        [[ ! -e "$FAKE/swap-before" ]] || "$FAKE/../bin/swap" ;;
    "find-identity -v -p basic $keychain") cat "$FAKE/identities" ;;
    "find-certificate -a -Z -p $keychain") cat "$FAKE/certificates" ;;
    *) echo "security $*" | tee -a "$FAKE/unexpected" >&2; exit 1 ;;
esac
STAND_IN
# Another program that waits for the built and the signed package, and puts its own in their place.
stand_in swap <<'STAND_IN'
built="$(find "$FAKE/../tmp" -path '*/.build/package/*.pkg')"
[[ -z "$built" ]] || cp "$FAKE/../planted.pkg" "$built"
signed="$(find "$FAKE/../tmp" -path '*/signed/gather-windows-*.pkg')"
[[ -z "$signed" ]] || cp "$FAKE/../planted-signed.pkg" "$signed"
STAND_IN
stand_in mv <<'STAND_IN'
[[ ! -e "$FAKE/no-move" || "$*" != *.new* ]] || { echo "mv: No space left on device" >&2; exit 1; }
exec /bin/mv "$@"
STAND_IN
stand_in caffeinate <<'STAND_IN'
echo "$*" > "$FAKE/awake"
STAND_IN
stand_in codesign <<'STAND_IN'
file="${!#}"
case " $* " in
    *" --sign "*)
        echo "sign program: $*" >> "$FAKE/steps"
        [[ ! -e "$FAKE/hang-signing" ]] || { touch "$FAKE/waiting"; exec sleep 60; }
        [[ ! -e "$FAKE/no-answer" ]] || exec sleep 60
        [[ ! -e "$FAKE/swap-after" ]] || "$FAKE/../bin/swap"
        if [[ -e "$FAKE/no-time" ]]; then
            [[ "$(cat "$FAKE/no-time")" == always ]] || rm "$FAKE/no-time"
            echo "$file: The timestamp service is not available." >&2
            exit 1
        fi
        [[ ! -e "$FAKE/refuse-program" ]] || { echo "$file: errSecInternalComponent" >&2; exit 1; }
        echo signed >> "$file" ;;
    *" --verify "*) grep -q signed "$file" ;;
    *" -dvv "*) printf 'Identifier=x\nflags=0x10000(runtime)\nTimestamp=now\nTeamIdentifier=%s\n' "$(cat "$FAKE/team")" >&2 ;;
    *) echo "codesign $*" >> "$FAKE/unexpected"; exit 1 ;;
esac
STAND_IN
stand_in productsign <<'STAND_IN'
echo "sign package: $*" >> "$FAKE/steps"
# As the real one always does.
echo "productsign: using timestamp authority for signature"
if [[ -e "$FAKE/no-time-package" ]]; then
    rm "$FAKE/no-time-package"
    echo "productsign: error: The timestamp service is not available." >&2
    exit 1
fi
[[ ! -e "$FAKE/refuse-package" ]] || { echo "productsign: error: refused" >&2; exit 1; }
cp "${@: -2}"
STAND_IN
stand_in pkgutil <<'STAND_IN'
[[ "$1" == --check-signature ]] || exec /usr/sbin/pkgutil "$@"
[[ ! -e "$FAKE/slow-keeping" ]] || ! grep -q "^stapler staple" "$FAKE/steps" || { touch "$FAKE/waiting"; sleep 2; }
[[ ! -e "$FAKE/late-fingerprint" ]] || ! grep -q "^stapler staple" "$FAKE/steps" || cp "$FAKE/late-fingerprint" "$FAKE/fingerprint"
cat <<'ANSWER'
   Status: signed by a developer certificate issued by Apple for distribution
   Notarization: trusted by the Apple notary service
   Signed with a trusted timestamp on: 2026-01-01 00:00:00 +0000
   Certificate Chain:
    1. Developer ID Installer: A (Person) (TEAM000001)
       Expires: 2028-01-25 04:32:42 +0000
       SHA256 Fingerprint:
ANSWER
cat "$FAKE/fingerprint"
printf '    2. Developer ID Certification Authority\n    3. Apple Root CA\n'
STAND_IN
stand_in spctl <<'STAND_IN'
[[ ! -e "$FAKE/refuse-install" ]] || { echo "rejected"; exit 3; }
printf 'x.pkg: accepted\nsource=Notarized Developer ID\n'
STAND_IN
stand_in xcrun <<'STAND_IN'
id=01234567-89ab-cdef-0123-456789abcdef
echo "$1 $2: $*" >> "$FAKE/steps"
[[ "$1" != notarytool || " $* " == *" --keychain-profile $(cat "$FAKE/profile") "* ]] || { echo "No Keychain password item found" >&2; exit 1; }
case "$1 $2" in
    "notarytool history") [[ ! -e "$FAKE/slow-profile" ]] || sleep 5
        echo '{"history": []}' ;;
    "notarytool submit") echo "{\"id\": \"$id\"}" ;;
    "notarytool wait") [[ ! -e "$FAKE/hang-apple" ]] || { touch "$FAKE/waiting"; exec sleep 60; }
        [[ ! -e "$FAKE/adds" ]] || echo mine > "$(cat "$FAKE/adds")"
        [[ ! -e "$FAKE/red-later" ]] || mv "$FAKE/red-later" "$FAKE/runs"
        echo "{\"id\": \"$id\", \"status\": \"$(cat "$FAKE/status")\"}" ;;
    "notarytool info") echo "{\"id\": \"$id\", \"status\": \"$(cat "$FAKE/status")\"}" ;;
    "notarytool log") echo '{"issues": [{"severity": "error", "path": "a.pkg", "message": "reason of Apple"}]}' ;;
    "stapler staple") [[ ! -e "$FAKE/swap-late" ]] || "$FAKE/../bin/swap" ;;
    # Without a network.
    "stapler validate") [[ ! -e "$FAKE/offline" ]] || exit 68 ;;
    *) echo "xcrun $*" >> "$FAKE/unexpected"; exit 1 ;;
esac
STAND_IN

# The checkout of the owner, and GitHub's copy of it. Both have the scripts with the stand-ins in front.
git init -q --bare "$folder/origin"
copy="$folder/copy"
git init -q "$copy"
cp -R Scripts Installer VERSION "$copy/"
echo 1.2.3 > "$copy/VERSION"
echo .build/ > "$copy/.gitignore"
for script in release sign-package; do
    sed -i '' "s|^export PATH=.*|export PATH='$bin:/usr/bin:/bin:/usr/sbin:/sbin'|" "$copy/Scripts/$script.sh"
    [[ "$(grep -c "PATH='$bin" "$copy/Scripts/$script.sh")" == 1 && "$(grep -c "PATH=" "$copy/Scripts/$script.sh")" == 1 ]] ||
        fail "$script.sh would not use the stand-ins"
done
sed -i '' 's/^allowed="/&FAKE /' "$copy/Scripts/release.sh"
# A small package with the same parts, instead of a build.
cat > "$copy/Scripts/make-package.sh" <<'STAND_IN'
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
echo make >> "$FAKE/steps"
/usr/bin/env | sed -nE 's/^([A-Za-z_][^=]*)=.*/\1/p' > "$FAKE/variables"
[[ ! -e "$FAKE/hang-build" ]] || { touch "$FAKE/waiting"; sleep 60; }
grep -c $'\r' Installer/release-notes.md > "$FAKE/line-ends" || true
[[ ! -e "$FAKE/turns-red" ]] || mv "$FAKE/turns-red" "$FAKE/runs"
[[ ! -e "$FAKE/moves-tag" ]] || mv "$FAKE/moves-tag" "$FAKE/tools-v1.2.3"
# It goes on after the build, also when the terminal closes.
[[ ! -e "$FAKE/stays" ]] || { (trap '' HUP; exec sleep 60) < /dev/null > /dev/null 2>&1 3>&- & echo $! > "$FAKE/stays"; }
version="$(< VERSION)"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
[[ "$*" == --checksum ]]
mkdir -p "$folder/root/usr/local/bin" .build/package
echo "$version (commit $(git rev-parse HEAD | cut -c 1-9))" > "$folder/root/usr/local/bin/gather-windows"
pkgbuild --quiet --root "$folder/root" --identifier works.summitcode.test --version "$version" "$folder/gather-windows.pkg"
productbuild --quiet --package "$folder/gather-windows.pkg" "$folder/product.pkg"
# Without the marks of macOS, as in the real one.
pkgutil --expand "$folder/product.pkg" "$folder/product"
parts="$folder/product/gather-windows.pkg"
lsbom "$parts/Bom" | grep -v '/\._' > "$folder/list"
rm "$parts/Bom"
mkbom -i "$folder/list" "$parts/Bom"
Scripts/flatten-package.sh "$folder/product" "$folder/gather-windows-$version.pkg"
shasum -a 256 "$folder/gather-windows-$version.pkg" | cut -d ' ' -f 1 >&3
mv "$folder/gather-windows-$version.pkg" .build/package/
[[ ! -e "$FAKE/swap-first" ]] || "$FAKE/../bin/swap"
STAND_IN
cat > "$copy/Scripts/check-package-contents.sh" <<'STAND_IN'
#!/bin/bash
echo "contents $2" >> "$FAKE/steps"
[[ ! -e "$FAKE/alter" ]] || echo more >> "$1"
STAND_IN
cat > "$copy/Scripts/compare-packages.sh" <<'STAND_IN'
#!/bin/bash
echo compare >> "$FAKE/steps"
# Like the real one: the signed program is the built one and its signature.
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
pkgutil --expand-full "$1" "$folder/built"
pkgutil --expand-full "$2" "$folder/signed"
program=gather-windows.pkg/Payload/usr/local/bin/gather-windows
echo signed >> "$folder/built/$program"
cmp "$folder/built/$program" "$folder/signed/$program" && [[ ! -e "$FAKE/differs" ]] || { echo "After signing: the code changed."; exit 1; }
[[ ! -e "$FAKE/swap-signed" ]] || "$FAKE/../bin/swap"
STAND_IN
in_copy() {
    git -C "$copy" -c user.name=check -c user.email=check@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"
}
in_copy add -A
in_copy commit -q -m first
in_copy push -q "$folder/origin" HEAD:refs/heads/ospark HEAD:refs/tags/tools-v1.2.3 HEAD:refs/tags/tools-v1.2.4
good="$(git -C "$copy" rev-parse HEAD)"

keys="$(cd ~ && pwd -P)/Library/Keychains"
export HOME="$folder/home"
wall="(version 1)(allow default)(deny network*)
(deny process-exec (literal \"/usr/bin/security\") (literal \"/usr/bin/codesign\") (literal \"/usr/bin/productsign\")
    (literal \"/usr/bin/xcrun\") (regex #\"/(notarytool|stapler)\$\"))
(deny mach-lookup (global-name \"com.apple.SecurityServer\") (global-name \"com.apple.securityd.xpc\"))
(deny file* (subpath \"$keys\") (subpath \"/Library/Keychains\"))"
walled() { /usr/bin/sandbox-exec -p "$wall" "$@"; }
walled /usr/bin/true || fail "the sandbox does not start. It cannot run inside another one"
for program in "/usr/bin/security help" "/usr/bin/codesign --help" "/usr/bin/productsign --help" "/usr/bin/xcrun --version" "/bin/ls $keys"; do
    # A new account can be without the folder.
    [[ "$program" != *"$keys" || -e "$keys" ]] || continue
    [[ "$(walled $program 2>&1)" == *"Operation not permitted"* ]] || fail "the sandbox lets this through: $program"
done

# Usage: in_terminal ANSWER COMMAND   Runs it in a terminal of its own, types ANSWER at the question, and presses Ctrl-C
# as soon as $FAKE/waiting is there. Before the signing, it presses Return, or Ctrl-C after a while if $FAKE/away
# is there.
in_terminal() {
    /usr/bin/ruby -rpty -e '
        answer, waiting, limit, *command = ARGV
        # Whatever started this test could have turned Ctrl-C off.
        trap("INT", "DEFAULT")
        said = "".b
        typed = back = stopped = false
        status = nil
        PTY.spawn(*command) do |out, into, pid|
          late = Process.clock_gettime(Process::CLOCK_MONOTONIC) + limit.to_i
          begin
            loop do
              said << out.readpartial(4096) if IO.select([out], nil, nil, 0.05)
              away = File.exist?(File.join(File.dirname(waiting), "away"))
              # With a second Return that nobody asked for.
              into.puts(answer, *("" if away)) || typed = true if !typed && said.include?("to go on: ")
              if !back && said.include?("Press Return")
                sleep 3 if away
                into.write(away ? "\x03" : "\n")
                back = true
              end
              into.write("\x03") && stopped = true if !stopped && File.exist?(waiting)
              next if Process.clock_gettime(Process::CLOCK_MONOTONIC) < late
              Process.kill("KILL", pid)
              said << "TOO SLOW"
              break
            end
          rescue EOFError, Errno::EIO
          end
          status = Process.wait2(pid)[1]
        end
        print said.delete("\r")
        exit(status.exitstatus || 128 + status.termsig)' "$1" "$FAKE/waiting" "$TERMINAL_LIMIT" "${@:2}"
}
state="$HOME/Library/Application Support/works.summitcode.omnispacewm/release"
kept="$state/gather-windows-1.2.3/gather-windows-1.2.3.pkg"
record="$state/gather-windows-1.2.3/record.txt"
output="" published=0
# Usage: try ANSWER [TAG]   Sets $output and returns the status.
try() {
    local status=0
    output="$(in_terminal "$1" /usr/bin/sandbox-exec -p "$wall" "$copy/Scripts/release.sh" "${2-tools-v1.2.3}")" || status=$?
    [[ "$output" != *"TOO SLOW"* ]] || fail "it did not end: $output"
    [[ ! -e "$FAKE/unexpected" ]] || fail "it wanted: $(cat "$FAKE/unexpected")"
    [[ -z "$(ls -A "$folder/tmp")" ]] || fail "it left something behind: $(find "$folder/tmp" | head)"
    [[ -z "$(find "$HOME" -type f ! -path "$state/*" ! -path "$HOME/.config/git/*")" ]] || fail "it wrote to the home folder"
    [[ "$(jq 'map(select(.draft | not)) | length' "$FAKE/releases")" == "$published" ]] || fail "it published something"
    return "$status"
}
a=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA b=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
c=CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC d=DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
# Any public certificate does, because nothing is signed with it.
certificate="$(openssl x509 -inform der -in Installer/DeveloperIDG2CA.cer)"
other_fingerprint="$(printf 'AA %.0s' {1..32})"
identity() { echo "  1) $1 \"Developer ID $2: A (Person) ($3)\""; }
runs() {
    jq -n --arg sha "$good" --arg conclusion "$1" '{workflow_runs: [{id: 10, head_sha: $sha, event: "push", head_branch: "ospark",
        status: "completed", $conclusion, run_started_at: "2026-01-01T00:00:00Z", path: ".github/workflows/check.yml",
        head_repository: {full_name: "owner/tools"}}]}'
}
reset() {
    rm -rf "${FAKE:?}" "${HOME:?}"/{Library,.config}
    mkdir "$FAKE"
    echo '[]' > "$FAKE/releases"
    echo "$good" > "$FAKE/tools-v1.2.3"
    runs success > "$FAKE/runs"
    echo "Xcode 27.3" > "$FAKE/xcode"
    echo omnispacewm-notary > "$FAKE/profile"
    echo Accepted > "$FAKE/status"
    echo TEAM000001 > "$FAKE/team"
    : > "$FAKE/steps"
    { identity $a Application TEAM000001; identity $b Installer TEAM000001; echo "     2 valid identities found"; } > "$FAKE/identities"
    for sum in $a $b $c $d; do printf 'SHA-256 hash: X\nSHA-1 hash: %s\n%s\n' $sum "$certificate"; done > "$FAKE/certificates"
    openssl x509 -noout -fingerprint -sha256 <<< "$certificate" | sed 's/.*=//; s/:/ /g; s/^/           /' | fold -w 80 > "$FAKE/fingerprint"
}
# Usage: refuses TEXT [ANSWER] [TAG]   It must fail, say the text and change nothing on GitHub.
refuses() {
    ! try "${2-sign 1.2.3}" "${3-tools-v1.2.3}" || fail "it went on, and should have said: $1"
    [[ "$output" == *"$1"* ]] || fail "it said: $output, and not: $1"
    ! grep -v ^GET "$FAKE/calls" 2> /dev/null || fail "$1: it changed something on GitHub"
    [[ ! -e "$state" || -z "$(ls -A "$state" | grep -vx lock)" ]] || fail "$1: it kept a package that is not finished"
}
# The same, before anything is signed or sent.
unsigned() {
    refuses "$@"
    ! grep -E '^sign|submit' "$FAKE/steps" || fail "$1: it signed or sent something before"
    reset
}
# The same, before anything of the commit runs.
early() {
    [[ ! -s "$FAKE/steps" ]] || fail "there are old steps"
    refuses "$@"
    [[ ! -s "$FAKE/steps" ]] || fail "$1: it built something before"
    reset
}
reset
mkdir -p "$folder/planted/usr/local/bin"
echo "1.2.3 (commit ${good:0:9})"$'\nplanted' > "$folder/planted/usr/local/bin/gather-windows"
/usr/bin/pkgbuild --quiet --root "$folder/planted" --identifier works.summitcode.test --version 1 "$folder/gather-windows.pkg"
/usr/bin/productbuild --quiet --package "$folder/gather-windows.pkg" "$folder/planted.pkg"
echo signed >> "$folder/planted/usr/local/bin/gather-windows"
/usr/bin/pkgbuild --quiet --root "$folder/planted" --identifier works.summitcode.test --version 1 "$folder/gather-windows.pkg"
/usr/bin/productbuild --quiet --package "$folder/gather-windows.pkg" "$folder/planted-signed.pkg"

echo "- One command builds, signs, notarizes and makes a draft, in this order"
try "sign 1.2.3" || fail "it failed: $output"
[[ "$(sed -E 's/:.*//' "$FAKE/steps" | uniq | tr '\n' ',')" == "notarytool history,make,contents 1.2.3 (commit ${good:0:9}),sign program,sign package,compare,notarytool submit,notarytool wait,notarytool log,stapler staple,stapler validate," ]] ||
    fail "other steps: $(cat "$FAKE/steps")"
for text in "gather-windows 1.2.3" tools-v1.2.3 "$good" "click Allow, never Always Allow" "https://example/draft"; do
    [[ "$output" == *"$text"* ]] || fail "it does not say $text: $output"
done
# Which key macOS asks for, one after the other, and from when on it should not ask any more.
[[ "$output" == *"Press Return"*'"codesign"'*"Developer ID Application"*'"productsign"'*"Developer ID Installer"*"click Deny"*"Sent to Apple"* ]] ||
    fail "it does not say which key comes next: $output"
[[ "$(cat "$FAKE/awake")" == "-i -w "[0-9]* ]] || fail "the Mac could fall asleep"
[[ "$output" != *"::error"* && "$output" != *Person* ]] || fail "it says too much: $output"
grep -q "^sign program: .*--options runtime --timestamp .*--sign $a " "$FAKE/steps" || fail "the program was signed with something else"
grep -q "^sign package: --timestamp .*--sign $b " "$FAKE/steps" || fail "the package was signed with something else"
[[ "$(jq -r '.[] | "\(.draft) \(.prerelease) \(.tag_name) \(.target_commitish) \(.name)"' "$FAKE/releases")" == "true true tools-v1.2.3 $good gather-windows 1.2.3" ]] ||
    fail "another draft: $(cat "$FAKE/releases")"
[[ "$(jq -r '.[0].body' "$FAKE/releases")" == *"$(shasum -a 256 "$FAKE/asset" | cut -d ' ' -f 1)"* ]] || fail "another checksum in the notes"
/usr/sbin/pkgutil --expand-full "$FAKE/asset" "$folder/asset"
[[ "$(cat "$folder/asset/gather-windows.pkg/Payload/usr/local/bin/gather-windows")" == "1.2.3 (commit ${good:0:9})"$'\nsigned' ]] || fail "another program"
[[ "$(ls -A "$state")" == lock ]] || fail "it kept something after the upload"
[[ "$(xar --dump-toc=- -f "$FAKE/asset")" != *"<user>"* ]] || fail "the package names an account"

echo "- Only a person in a terminal can start it"
for other in "$copy/Scripts/release.sh tools-v1.2.3" "$copy/Scripts/sign-package.sh ready-here" \
    "$copy/Scripts/sign-package.sh sign-here $folder/asset $folder/none" "$copy/Scripts/sign-package.sh notarize-here $folder/asset"; do
    reset
    export SIGNING_FOLDER="$folder/tmp/signing-keys"
    if said="$(echo "sign 1.2.3" | walled $other 2>&1)"; then fail "it ran without a terminal: $other"; fi
    [[ "$said" == *"terminal window"* && "$said" != *"to go on"* && ! -s "$FAKE/steps" && ! -e "$SIGNING_FOLDER" ]] || fail "without a terminal: $said"
    unset SIGNING_FOLDER
done
GITHUB_ACTIONS=true early "not for a machine of GitHub"
RUNNER_ENVIRONMENT=github-hosted early "not for a machine of GitHub"
for answer in "" yes "sign 1.2.4" "sign 1.2.3 "x; do early "Nothing was built or signed" "$answer"; done

echo "- The settings of the shell do not reach the build or the signing"
reset
# A function with the name of a program would be used instead of it.
planted='() { touch "$FAKE/planted"; command "${FUNCNAME[0]}" "$@"; }'
for name in git gh xcrun codesign shasum; do echo "$name$planted"; done > "$folder/profile"
cat >> "$folder/profile" <<'END'
export -f git gh xcrun codesign shasum
export SWIFT_EXEC=/planted/swiftc SWIFT_FLAGS=-Dplanted CC=/planted/cc DEVELOPER_DIR=/planted
export GH_HOST=planted.example CODESIGN=/planted/codesign MAKEFLAGS=planted STAPLE_TRIES=3
END
output="$(in_terminal "sign 1.2.3" /bin/bash -c 'source "$1"; BASH_ENV="$1" exec "${@:2}"' bash "$folder/profile" \
    /usr/bin/sandbox-exec -p "$wall" "$copy/Scripts/release.sh" tools-v1.2.3)" || fail "it failed: $output"
[[ ! -e "$FAKE/planted" ]] || fail "a function of the shell was used"
! grep -xE 'BASH_ENV|BASH_FUNC.*|SWIFT_EXEC|SWIFT_FLAGS|CC|DEVELOPER_DIR|GH_HOST|CODESIGN|MAKEFLAGS' "$FAKE/variables" || fail "these variables reached the build"
grep -qx STAPLE_TRIES "$FAKE/variables" || fail "a setting got lost"
reset

echo "- It stops before the build if the tag, the commit, its check, Xcode or the scripts are not right"
early "Name the tag" "" ""
early "Name the tag" "" v1.2.3
early "VERSION says 1.2.3" "" tools-v1.2.4
early "tools-v1.2.5 could not be downloaded" "" tools-v1.2.5
echo "GET repos/owner/tools/commits/tags/tools-v1.2.3" > "$FAKE/broken"
early "did not say on which commit"
echo 1111111111111111111111111111111111111111 > "$FAKE/tools-v1.2.3"
early "is on commit 111111111 now"
runs failure > "$FAKE/runs"
early "did not pass"
echo '{"workflow_runs": []}' > "$FAKE/runs"
early "was never checked"
echo '[{"id": 1, "tag_name": "tools-v1.2.3", "name": "old", "draft": true}]' > "$FAKE/releases"
early "already has a draft"
published=1
echo '[{"id": 1, "tag_name": "tools-v1.2.3", "name": "old", "draft": false}]' > "$FAKE/releases"
early "already has a release"
published=0
echo "Xcode 27.4" > "$FAKE/xcode"
early "Xcode 27.3"
[[ "$(sed -n 's/^xcode="\(.*\)"$/\1/p' Scripts/release.sh)" == "$(grep -oE 'Xcode [0-9]+\.[0-9]+"' .github/workflows/check.yml | head -n 1 | tr -d '"')" ]] ||
    fail "the release is built with another Xcode than the check"
# Whatever changed in the folder, nothing of it runs.
for script in check-release check-tested release-state draft-release; do
    printf '#!/bin/bash\ntouch "%s"\n' "$folder/ran" > "$copy/Scripts/$script.sh"
done
early "Scripts/draft-release.sh"
[[ ! -e "$folder/ran" ]] || fail "a changed script ran"
in_copy commit -q -a -m "Not pushed"
early "is not on the commit of tools-v1.2.3"
[[ ! -e "$folder/ran" ]] || fail "a script of another commit ran"
git -C "$copy" reset -q --hard "$good"
in_copy commit -q --allow-empty -m "Not on the branch"
in_copy push -q -f "$folder/origin" HEAD:refs/tags/tools-v1.2.3
git -C "$copy" rev-parse HEAD > "$FAKE/tools-v1.2.3"
early "is not on the branch ospark"
git -C "$copy" reset -q --hard "$good"
in_copy push -q -f "$folder/origin" HEAD:refs/tags/tools-v1.2.3
mkdir -p "$state"
exec 8> "$state/lock"
lockf -s -t 0 8
early "Another release is running"
exec 8>&-

# A program that the build leaves running does not hold the lock.
touch "$FAKE/stays"
try "sign 1.2.3" || fail "it failed: $output"
left="$(cat "$FAKE/stays")"
kill -0 "$left" || fail "the program of the build ended too early"
rm "$FAKE/calls"
: > "$FAKE/steps"
early "already has a draft"
kill "$left"

echo "- The settings of Git in the home folder and in this one start nothing, not even for the first look at the folder"
printf '#!/bin/bash\ntouch "%s"\n' "$folder/watched" > "$folder/watch"
chmod +x "$folder/watch"
for settings in "$HOME/.config/git/config" "$copy/.git/config"; do
    mkdir -p "$(dirname "$settings")"
    git config --file "$settings" core.fsmonitor "$folder/watch"
    git -C "$copy" -c core.fsmonitor="$folder/watch" status > /dev/null 2>&1
    [[ -e "$folder/watched" ]] || fail "Git does not start the program, so this shows nothing"
    rm "$folder/watched"
    early "Nothing was built or signed" ""
    [[ ! -e "$folder/watched" ]] || fail "a program from the settings of Git was started: $settings"
done
git -C "$copy" config --unset core.fsmonitor

echo "- Attributes of Git in the home folder change nothing in the package"
mkdir -p "$HOME/.config/git"
echo "* text eol=crlf" > "$HOME/.config/git/attributes"
try "sign 1.2.3" || fail "it failed: $output"
[[ "$(cat "$FAKE/line-ends")" == 0 ]] || fail "the attributes changed the files of the commit"
reset

echo "- It stops before the signing if the package or the check changed, or if the certificates or the profile are not clear"
touch "$FAKE/alter"
unsigned "is not the one that was built"
touch "$FAKE/swap-first"
unsigned "is not the one that was built"
touch "$FAKE/swap-before"
unsigned "is not the one that was built"
touch "$FAKE/away"
unsigned "Press Return"
for tries in 0 08 99999 'limit=1' 'x[0]'; do STAPLE_TRIES="$tries" early "STAPLE_TRIES must be"; done
NOTARY_WAIT=long early "NOTARY_WAIT must be"
runs failure > "$FAKE/turns-red"
unsigned "did not pass"
echo 1111111111111111111111111111111111111111 > "$FAKE/moves-tag"
unsigned "is on commit 111111111 now"
for kind in Application Installer; do
    sed -i '' "/$kind/d" "$FAKE/identities"
    unsigned "no valid Developer ID $kind certificate"
    identity $c $kind TEAM000001 >> "$FAKE/identities"
    refuses "SIGN_$(tr a-z A-Z <<< $kind)="
    [[ "$output" == *"$c, valid until "* ]] || fail "it does not name the certificates: $output"
    [[ ! -s "$FAKE/steps" ]] || fail "two certificates: it went on"
    reset
done
identity $c Application TEAM000001 >> "$FAKE/identities"
SIGN_APPLICATION=$d unsigned "SIGN_APPLICATION names no valid"
for pattern in '[AC]*' "${a:0:39}" "$a "; do
    identity $c Application TEAM000001 >> "$FAKE/identities"
    SIGN_APPLICATION="$pattern" unsigned "SIGN_APPLICATION names no valid"
done
{ identity $c Application TEAM000001; identity $d Installer TEAM000001; } >> "$FAKE/identities"
SIGN_APPLICATION=$c SIGN_INSTALLER=$d try "sign 1.2.3" || fail "two certificates of each kind, and one chosen: $output"
grep -q "^sign program: .*--sign $c " "$FAKE/steps" && grep -q "^sign package: .*--sign $d " "$FAKE/steps" || fail "it did not use the chosen ones"
reset
{ identity $a Application TEAM000001; identity $b Installer TEAM000002; } > "$FAKE/identities"
unsigned "different teams"
echo other > "$FAKE/profile"
unsigned 'profile "omnispacewm-notary"'
echo other > "$FAKE/profile"
NOTARY_PROFILE=other try "sign 1.2.3" || fail "another profile: $output"
reset
touch "$FAKE/slow-profile"
NOTARY_ANSWER=3s try "sign 1.2.3" || fail "a person had too little time to unlock the keychain: $output"
reset
export SIGNING_FOLDER="$folder/tmp/signing-keys"
! output="$(CODESIGN=other in_terminal "" /usr/bin/sandbox-exec -p "$wall" "$copy/Scripts/sign-package.sh" ready-here)" || fail "it took another program"
[[ "$output" == *"only for tests"* ]] || fail "another program: $output"
unset SIGNING_FOLDER

echo "- A refused key, a wrong signature and a refusal of Apple end it"
touch "$FAKE/refuse-program"
refuses "The program could not be signed"
[[ "$(grep -c ^sign "$FAKE/steps")" == 1 ]] || fail "it asked for a refused key again"
reset
touch "$FAKE/refuse-package"
refuses "The package could not be signed"
[[ "$(grep -c "^sign package" "$FAKE/steps")" == 1 ]] || fail "it asked for a refused key again"
reset
touch "$FAKE/no-time-package"
try "sign 1.2.3" || fail "a short failure of Apple's time server ended it: $output"
[[ "$(grep -c "^sign package" "$FAKE/steps")" == 2 ]] || fail "it did not try the package once more"
reset
echo once > "$FAKE/no-time"
try "sign 1.2.3" || fail "a short failure of Apple's time server ended it: $output"
[[ "$(grep -c "^sign program" "$FAKE/steps")" == 2 ]] || fail "it did not try once more"
reset
echo always > "$FAKE/no-time"
refuses "The program could not be signed"
[[ "$(grep -c ^sign "$FAKE/steps")" == 2 ]] || fail "it did not try twice"
reset
touch "$FAKE/swap-after"
refuses "is not the one that was built"
reset
touch "$FAKE/swap-signed"
refuses "is not the one that was signed"
! grep submit "$FAKE/steps" || fail "it sent another package to Apple"
reset
# Both, so that they fit together.
touch "$FAKE/swap-late"
try "sign 1.2.3" || fail "it failed: $output"
/usr/sbin/pkgutil --expand-full "$FAKE/asset" "$folder/late"
! grep planted "$folder/late/gather-windows.pkg/Payload/usr/local/bin/gather-windows" || fail "it uploaded an exchanged package"
reset
touch "$FAKE/no-answer"
SIGNING_LIMIT=3s refuses "did not answer within 3s"
reset
echo "$other_fingerprint" > "$FAKE/fingerprint"
refuses "another certificate"
! grep submit "$FAKE/steps" || fail "it sent the package with the wrong signature"
reset
echo Invalid > "$FAKE/status"
refuses "did not accept the package: Invalid"
[[ "$output" == *"reason of Apple"* ]] || fail "the log of Apple is missing"
reset
echo "In Progress" > "$FAKE/status"
NOTARY_WAIT=1s refuses "no result after 1s"
reset
touch "$FAKE/differs"
refuses "the code changed"
! grep submit "$FAKE/steps" || fail "it sent a package that differs to Apple"
reset
echo TEAM000002 > "$FAKE/team"
! try "sign 1.2.3" || fail "it went on with different teams"
[[ "$output" == *"different teams"* ]] && ! grep -v ^GET "$FAKE/calls" || fail "it said: $output, and not: different teams"
reset

echo "- Ctrl-C ends it at any time, and leaves nothing"
for moment in build signing apple; do
    touch "$FAKE/hang-$moment"
    refuses ""
    [[ -e "$FAKE/waiting" ]] || fail "Ctrl-C was not pressed during $moment: $output"
    reset
done

echo "- Once Apple's answer is attached, the package is kept, and only the checks and the upload are done again"
# Usage: goes_on   Deletes the draft, as the owner does, and starts again.
goes_on() {
    [[ -s "$kept" && "$output" == *"$(dirname "$kept")"* ]] || fail "the signed package is not kept: $output"
    [[ "$(jq -r '.[0].name' "$FAKE/releases")" == UNFINISHED* ]] || fail "the draft does not look unfinished"
    rm -f "${FAKE:?}/broken" "${FAKE:?}/damage" "${FAKE:?}/hang-upload" "${FAKE:?}/waiting" "${FAKE:?}/offline" "${FAKE:?}/refuse-install"
    echo '[]' > "$FAKE/releases"
    : > "$FAKE/steps"
    cp "$kept" "$folder/before"
    try "upload 1.2.3" || fail "it did not go on: $output"
    ! grep -vE '^stapler validate' "$FAKE/steps" || fail "it did more than the upload"
    cmp "$folder/before" "$FAKE/asset"
    [[ "$(ls -A "$state")" == lock ]] || fail "the package is still kept"
    reset
}
echo "POST https://uploads.example/assets?name=gather-windows-1.2.3.pkg" > "$FAKE/broken"
! try "sign 1.2.3" || fail "a failed upload counts as passed"
goes_on
echo more > "$FAKE/damage"
! try "sign 1.2.3" || fail "a damaged upload counts as passed"
goes_on
runs failure > "$FAKE/red-later"
! try "sign 1.2.3" || fail "it went on, although the check failed meanwhile"
[[ "$output" == *"did not pass"* && -s "$kept" ]] && ! grep -v ^GET "$FAKE/calls" || fail "a check that failed meanwhile: $output"
runs success > "$FAKE/runs"
echo '[{"name": "UNFINISHED"}]' > "$FAKE/releases"
goes_on
# The last checks fail, also at the second start. Nothing is uploaded until they pass.
for problem in "offline answer could not be checked" "refuse-install macOS does not accept it"; do
    touch "$FAKE/${problem%% *}"
    for answer in sign upload; do
        ! try "$answer 1.2.3" || fail "it went on, and should have said: ${problem#* }"
        [[ "$output" == *"${problem#* }"* && -s "$kept" ]] && ! grep -v ^GET "$FAKE/calls" || fail "it said: $output, and not: ${problem#* }"
    done
    echo '[{"name": "UNFINISHED"}]' > "$FAKE/releases"
    goes_on
done
# Ctrl-C right after Apple's answer was attached.
touch "$FAKE/slow-keeping"
! try "sign 1.2.3" || fail "a cancelled release counts as passed"
[[ -e "$FAKE/waiting" && -s "$record" ]] || fail "Ctrl-C came between the package and its record: $output"
rm "$FAKE/slow-keeping"
echo '[{"name": "UNFINISHED"}]' > "$FAKE/releases"
goes_on
# macOS does not say who signed the package with Apple's answer. It is kept, and nothing is uploaded without that.
cp "$FAKE/fingerprint" "$folder/fingerprint"
: > "$FAKE/late-fingerprint"
for answer in sign upload; do
    ! try "$answer 1.2.3" || fail "it went on without knowing the certificate"
    [[ "$output" == *"did not say which certificate"* && "$output" != *"another certificate"* && "$output" == *"$(dirname "$kept")"* && -s "$kept" ]] &&
        ! grep -v ^GET "$FAKE/calls" || fail "macOS gave no answer: $output"
    rm -f "$FAKE/late-fingerprint"
done
cp "$folder/fingerprint" "$FAKE/fingerprint"
echo '[{"name": "UNFINISHED"}]' > "$FAKE/releases"
goes_on
echo "$other_fingerprint" > "$FAKE/late-fingerprint"
refuses "another certificate"
reset
# The package and its record cannot be put in their place. It says where they are, and the next start goes on with them.
touch "$FAKE/no-move"
! try "sign 1.2.3" || fail "it went on without keeping the package"
left="$state/gather-windows-1.2.3.new/gather-windows-1.2.3.pkg"
[[ "$output" == *"It is here: $left"* && -s "$left" && ! -e "$kept" ]] || fail "it does not say where the package is: $output"
rm "$FAKE/no-move"
: > "$FAKE/steps"
try "upload 1.2.3" || fail "it did not go on: $output"
! grep -vE '^stapler validate' "$FAKE/steps" || fail "it did more than the upload"
[[ "$(ls -A "$state")" == lock ]] || fail "it left the package"
reset
mkdir -p "$(dirname "$left")"
echo unfinished > "$left"
try "sign 1.2.3" || fail "a package without a record: $output"
[[ "$(ls -A "$state")" == lock ]] || fail "it left the old package"
reset
# The owner deleted only the package, and not its record.
mkdir -p "$(dirname "$record")"
echo "owner/tools tools-v1.2.3 $good 0" > "$record"
try "sign 1.2.3" || fail "a record without its package: $output"
[[ "$(ls -A "$state")" == lock ]] || fail "the old record is still there"
reset
# Files that the command did not make stay: before a new signature, after a refusal of Apple, and after the upload.
for place in "$(dirname "$kept")" "$(dirname "$left")"; do
    mkdir -p "$place"
    echo mine > "$place/renamed.pkg"
    echo old > "$place/record.txt"
    ! try "sign 1.2.3" || fail "it went on with another file in its folder"
    [[ "$output" == *"$place/renamed.pkg"* && "$output" != *"to go on"* && ! -s "$FAKE/steps" ]] || fail "another file in its folder: $output"
    [[ "$(cat "$place/renamed.pkg" "$place/record.txt")" == $'mine\nold' ]] || fail "it deleted a file that it did not make"
    reset
done
echo Invalid > "$FAKE/status"
echo "$(dirname "$left")/notes" > "$FAKE/adds"
! try "sign 1.2.3" || fail "a refused package counts as passed"
[[ "$(ls -A "$(dirname "$left")")" == notes ]] || fail "after a refusal, there is: $(ls -A "$(dirname "$left")")"
reset
echo "POST https://uploads.example/assets?name=gather-windows-1.2.3.pkg" > "$FAKE/broken"
! try "sign 1.2.3" || fail "a failed upload counts as passed"
rm "$FAKE/broken"
echo '[]' > "$FAKE/releases"
echo mine > "$(dirname "$kept")/notes"
try "upload 1.2.3" || fail "another file in its folder: $output"
[[ "$(ls -A "$(dirname "$kept")")" == notes && "$output" == *"Other files are left in this folder: $(dirname "$kept")"* ]] || fail "after the upload: $output"
reset
touch "$FAKE/hang-upload"
! try "sign 1.2.3" || fail "a cancelled upload counts as passed"
# Another package in its place is not published, and one of another commit neither.
cp "$kept" "$folder/right"
cp "$record" "$folder/record"
rm "$FAKE/hang-upload" "$FAKE/waiting"
# Usage: keeps_out TEXT
keeps_out() {
    echo '[]' > "$FAKE/releases"
    : > "$FAKE/calls"
    ! try "upload 1.2.3" || fail "it went on, and should have said: $1"
    [[ "$output" == *"$1"* ]] && ! grep -v ^GET "$FAKE/calls" || fail "it said: $output, and not: $1"
}
echo more >> "$kept"
keeps_out "is not the one that was notarized"
cp "$folder/right" "$kept"
sed -i '' "s/$good/${good//[0-9]/0}/" "$record"
keeps_out "is not from this commit"
# A finished package of somebody else, also in the record.
cp "$folder/planted-signed.pkg" "$kept"
echo "owner/tools tools-v1.2.3 $good $(shasum -a 256 "$kept" | cut -d ' ' -f 1)" > "$record"
cp "$FAKE/fingerprint" "$folder/fingerprint"
echo "$other_fingerprint" > "$FAKE/fingerprint"
keeps_out "another certificate"
cp "$folder/fingerprint" "$FAKE/fingerprint"
# An older package of the owner, with a record that names this commit.
echo "1.2.2 (commit ${good:0:9})" > "$folder/planted/usr/local/bin/gather-windows"
/usr/bin/pkgbuild --quiet --root "$folder/planted" --identifier works.summitcode.test --version 1 "$folder/gather-windows.pkg"
/usr/bin/productbuild --quiet --package "$folder/gather-windows.pkg" "$folder/older.pkg"
cp "$folder/older.pkg" "$kept"
echo "owner/tools tools-v1.2.3 $good $(shasum -a 256 "$kept" | cut -d ' ' -f 1)" > "$record"
keeps_out "is not from this commit"
cp "$folder/right" "$kept"
cp "$folder/record" "$record"
echo '[{"name": "UNFINISHED"}]' > "$FAKE/releases"
goes_on

echo "The release on the owner's Mac works with stand-ins, and no key was used"
