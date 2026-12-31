#!/bin/bash
# Signs the package of gather-windows, and has Apple notarize it. The release workflow runs it on GitHub.
# Usage: sign-package.sh sign PACKAGE SIGNED [MACHINE]     signs the program in it, and the package
#        sign-package.sh program PACKAGE SIGNED [MACHINE]  signs only the program, for a test
#        sign-package.sh notarize SIGNED         sends it to Apple, waits, and attaches the answer to the file
#        sign-package.sh clean                   deletes what a run that was killed may have left
# On the owner's own Mac, for release.sh, with the keys of the login keychain. macOS asks the owner for each use, and nothing
# in the keychain changes. Only in a terminal window:
#        sign-package.sh ready-here              whether the certificates and the profile for Apple are there
#        sign-package.sh sign-here PACKAGE SIGNED CHECKSUM [MACHINE KEYCHAIN]   only if PACKAGE has this SHA-256
#        sign-package.sh own-here SIGNED         whether it is signed with the certificate of the owner
#        sign-package.sh notarize-here SIGNED CHECKSUM KEPT RECORD   only if SIGNED has this SHA-256. The result goes into the
#                                                new folder KEPT, with record.txt: RECORD and the SHA-256 of the result
# sign-here and notarize-here write the SHA-256 of their result to file descriptor 3.
# With MACHINE, sign-here is only for the test on a Mac that is thrown away: without a person, and with KEYCHAIN in place of
# the login keychain.
#
# MACHINE          `github-hosted` says that GitHub throws this machine away, so the temporary keychain goes on its list of
#                  keychains. A release cannot leave it out, because the signing programs look there for Apple's certificate
#                  in between. Works only with GITHUB_ACTIONS=true and RUNNER_ENVIRONMENT=github-hosted, which GitHub sets.
#                  `self-hosted` is only for the test in our own virtual Mac (docs/virtual-mac.md), and never for a release.
# SIGNING_FOLDER   A folder named signing-keys that does not exist yet. The keys are only there, and it is deleted at every end.
# SIGNING_LIMIT    For each command that could wait for a person, such as a hidden dialog. Default: 45s, or 5m for …-here
# SIGNING_PAUSE    Before the second try, if a signature failed. Default: 10s
# TRUSTD_PAUSE     After the restart of trustd, only with MACHINE. Default: 2s
# For signing:     DEVELOPER_ID_P12_BASE64, DEVELOPER_ID_P12_PASSWORD
# For Apple:       NOTARY_KEY_P8, NOTARY_KEY_ID, NOTARY_ISSUER_ID
# For …-here:      SIGN_APPLICATION, SIGN_INSTALLER: the SHA-1 of the certificate to use, if there are several valid ones
#                  NOTARY_PROFILE: the name that the owner gave to `notarytool store-credentials`. Default: omnispacewm-notary
# NOTARY_SUBMIT, NOTARY_WAIT, NOTARY_ANSWER   How long Apple has to take the package, for its result, and for every
#                  other answer. Default: 10m, 30m, 1m
# NOTARY_PAUSE     Before it asks for the result again, if the connection failed. Default: 15s
# STAPLE_TRIES, STAPLE_PAUSE   How often to ask for the answer to attach, and the time between. Default: 5, or 20 for …-here, and 15s
# Only for tests, and refused in the job that signs a release:
#                  SIGN_WITHOUT_TIMESTAMP=yes, CODESIGN, PRODUCTSIGN, NOTARYTOOL, STAPLER
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
scripts="$(cd "$(dirname "$0")" && pwd)"
source "$scripts/keychain-list.sh"
folder="${SIGNING_FOLDER:?}"
[[ "$folder" == /* ]] || folder="$PWD/$folder"
# This folder gets deleted, so it can be no other one by mistake.
[[ "$folder" == */signing-keys ]] || { echo "${GITHUB_ACTIONS:+::error::}SIGNING_FOLDER must be named signing-keys."; exit 1; }
# The only keychain that is ever changed or deleted here. The signing uses $signing_keychain, which can be the login keychain.
keychain="$folder/signing.keychain-db"
signing_keychain="$keychain"
child=""
here=no
trial=""
# The package that waits for Apple's answer, for notarize-here.
waiting=""

fail() {
    echo "${GITHUB_ACTIONS:+::error::}$1"
    exit 1
}

if [[ "${1:-}" == *-here ]]; then
    here=yes
    if [[ "$1" == sign-here && -n "${5:-}" ]]; then
        "$scripts/throwaway-mac.sh" "$5" || fail "This test needs a Mac that is thrown away."
        trial="${6:?}"
    else
        [[ -z "${GITHUB_ACTIONS:-}" && -t 0 && -t 1 ]] || fail "Run this yourself in a terminal window. It uses your keys."
    fi
    SIGNING_LIMIT="${SIGNING_LIMIT:-5m}"
    STAPLE_TRIES="${STAPLE_TRIES:-20}"
fi
if [[ $here == yes && -z "$trial" || "${GITHUB_JOB:-}" == sign ]]; then
    for name in SIGN_WITHOUT_TIMESTAMP CODESIGN PRODUCTSIGN NOTARYTOOL STAPLER; do
        [[ -z "${!name+set}" ]] || fail "$name is only for tests, not for a release."
    done
fi

# Usage: seconds NAME DEFAULT   Turns a setting like 30m into seconds.
seconds() {
    local text="${!1:-$2}"
    [[ "$text" =~ ^([1-9][0-9]*)([smh])$ ]] || { echo "${GITHUB_ACTIONS:+::error::}$1 must be like 30m or 45s, not $text." >&2; return 1; }
    case "${BASH_REMATCH[2]}" in
        s) echo "${BASH_REMATCH[1]}" ;;
        m) echo $((BASH_REMATCH[1] * 60)) ;;
        h) echo $((BASH_REMATCH[1] * 3600)) ;;
    esac
}
limit="$(seconds SIGNING_LIMIT 45s)"
# Bash would run a command that is in it.
[[ "${STAPLE_TRIES:=5}" =~ ^[1-9][0-9]{0,3}$ ]] || fail "STAPLE_TRIES must be a number from 1 to 9999."
# Unlike SECONDS, this does not change when the clock is set.
now() { perl -MTime::HiRes=clock_gettime,CLOCK_MONOTONIC -e 'print int(clock_gettime(CLOCK_MONOTONIC))'; }

# Every path here is inside the one folder. The keychain goes first, because macOS also has it in a list.
clean() {
    [[ -z "$child" ]] || kill "$child" 2> /dev/null || true
    if [[ -e "$keychain" ]]; then
        perl -e 'alarm shift; exec @ARGV' "$limit" security delete-keychain "$keychain" > /dev/null 2>&1 < /dev/null || true
    fi
    [[ -z "$waiting" ]] || { rm -f "$waiting" && rmdir "$(dirname "$waiting")"; } || true
    rm -rf "${folder:?}"
    [[ ! -e "$folder" ]] || { echo "${GITHUB_ACTIONS:+::error::}The folder with the keys could not be deleted."; return 1; }
    [[ $here == yes ]] || echo "The keys and the temporary keychain are deleted."
}

# In the background, so that a cancelled run can stop it and still delete the keys.
background() {
    "$@" <&0 3>&- &
    child=$!
    local status=0
    wait "$child" || status=$?
    child=""
    return "$status"
}
within() { background perl -e 'alarm shift; exec @ARGV' "$@"; }
limited() { within "$limit" "$@"; }
# The command goes through a pipe, because every program can read the arguments of another one.
keychain_command() { limited security -i < <(printf '%s\n' "$1") > "$folder/output" 2>&1; }
quoted() {
    local text="${1//\\/\\\\}"
    printf '"%s"' "${text//\"/\\\"}"
}
# Apple's tools print the name on the certificate.
without_names() { sed -E 's/(Developer ID (Application|Installer)): [^"”]*/\1: …/g' "$folder/output"; }

# Usage: signature FILE COMMAND   Runs COMMAND, which makes or changes $attempt. If it fails, it runs once more, because
# it needs Apple's server for the time. The second try starts anew. FILE is copied to $attempt first, if it is not empty.
signature() {
    local file="$1" try
    shift
    for try in first second; do
        rm -rf "${folder:?}/attempt"
        mkdir "$folder/attempt"
        [[ -z "$file" ]] || cp -p "$file" "$attempt"
        ! limited "$@" < /dev/null > "$folder/output" 2>&1 || return 0
        without_names
        ! grep -qi "unable to build chain" "$folder/output" || echo "macOS did not find every certificate up to the root."
        # A person who refused is not asked again, but Apple's server for the time is. productsign names it every time.
        [[ $here == no ]] || grep -vi "using timestamp authority" "$folder/output" | grep -qi "timestamp" || return 1
        echo "The $try try to sign failed."
        [[ $try == second ]] || background sleep "$signing_pause"
    done
    return 1
}

start() {
    [[ ! -e "$folder" ]] || fail "The folder for the keys exists already."
    mkdir -m 700 "$folder"
    trap clean EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
}

# Makes the keychain, and sets the hash of the one certificate and the name of the other.
open_keychain() {
    local file="$folder/certificates.p12" password identities kind
    local certificates="${DEVELOPER_ID_P12_BASE64:-}" p12_password="${DEVELOPER_ID_P12_PASSWORD:-}"
    unset DEVELOPER_ID_P12_BASE64 DEVELOPER_ID_P12_PASSWORD
    # Before the certificates are unpacked.
    [[ "$machine" == none ]] || read_keychains "$folder/output" || fail "$problem"
    # Without a password, macOS would open a dialog.
    [[ -n "$certificates" && -n "$p12_password" ]] || fail "The certificates or their password are missing."
    [[ "$p12_password" != *$'\n'* ]] || fail "The password of the certificates has more than one line."
    printf '%s' "$certificates" | base64 -D > "$file" || fail "The certificates are not in Base64."

    password="$(openssl rand -hex 32)"
    keychain_command "create-keychain -p $password $(quoted "$keychain")" || fail "The temporary keychain could not be made."
    # Without this it could lock itself and ask for its password.
    keychain_command "set-keychain-settings $(quoted "$keychain")" || fail "The temporary keychain could not be set up."
    keychain_command "unlock-keychain -p $password $(quoted "$keychain")" || fail "The temporary keychain could not be opened."
    keychain_command "import $(quoted "$file") -k $(quoted "$keychain") -f pkcs12 -P $(quoted "$p12_password") -T /usr/bin/codesign -T /usr/bin/productsign" ||
        fail "The certificates could not be read. Is their password the right one?"
    rm "$file"
    keychain_command "set-key-partition-list -S apple-tool:,apple: -s -k $password $(quoted "$keychain")" ||
        fail "The signing programs did not get access to the keys."
    # Apple's public certificate between the two and Apple's root. This does not make macOS trust anything more.
    # The file of the owner may have it too, and macOS refuses to add it twice.
    local between="$scripts/../Installer/DeveloperIDG2CA.cer" fingerprint
    fingerprint="$(shasum -a 256 "$between" | cut -d ' ' -f 1 | tr a-f A-F)"
    limited security find-certificate -a -Z -p "$keychain" < /dev/null > "$folder/certificates" 2>&1 ||
        fail "The certificates in the temporary keychain could not be listed."
    if ! grep -qF "$fingerprint" "$folder/certificates"; then
        limited security import "$between" -k "$keychain" < /dev/null > "$folder/output" 2>&1 ||
            fail "Apple's intermediate certificate could not be added."
    fi
    limited security find-identity "$keychain" < /dev/null > "$folder/output" 2>&1 || fail "The temporary keychain could not be read."
    identities="$(grep -oE '[0-9A-F]{40} "Developer ID (Application|Installer): .*"' "$folder/output" | sort -u)" ||
        fail "The file has no Developer ID certificate with its key."
    for kind in Application Installer; do
        [[ "$(grep -c "\"Developer ID $kind: " <<< "$identities")" == 1 ]] ||
            fail "The file must have exactly one Developer ID $kind certificate with its key."
        # The one with this key. The file may also have an older one of the same name, without a key.
        fingerprint="$(sed -nE "s/^([0-9A-F]{40}) \"Developer ID $kind: .*/\1/p" <<< "$identities")"
        certificate "$fingerprint" | openssl x509 -noout -checkend 0 > /dev/null ||
            fail "The Developer ID $kind certificate has expired."
    done
    application="$(sed -nE 's/^([0-9A-F]{40}) "Developer ID Application: .*/\1/p' <<< "$identities")"
    installer="$(sed -nE 's/^[0-9A-F]{40} "(Developer ID Installer: .*)"$/\1/p' <<< "$identities")"

    # The signing programs find the certificate in between through trustd, and only in the keychains of this list. GitHub's
    # machine has Apple's in its System keychain too, but no release should depend on that. A trustd that ran before
    # misses every change of the list until it is restarted. killall reaches only the one of this user, and macOS starts it
    # again. Deleting the keychain takes it off the list.
    [[ "$machine" != none ]] || return 0
    limited security list-keychains -d user -s "$keychain" "${keychains[@]}" < /dev/null || fail "The list of keychains could not be changed."
    limited killall trustd < /dev/null || echo "trustd was not restarted, so a certificate up to the root could be missing. The signing shows it."
    background sleep "$trustd_pause"
}

# Finds the two certificates in the login keychain, and sets the hash of each. It only reads, and never picks one of several.
own_identities() {
    local kind setting wanted found hash end team other=""
    limited security login-keychain < /dev/null > "$folder/output" 2>&1 || fail "macOS did not name the login keychain."
    signing_keychain="${trial:-$(sed -nE 's/^ *"(\/.+)"$/\1/p' "$folder/output")}"
    [[ -n "$signing_keychain" ]] || fail "macOS did not name the login keychain."
    limited security find-certificate -a -Z -p "$signing_keychain" < /dev/null > "$folder/certificates" 2>&1 &&
        limited security find-identity -v -p basic "$signing_keychain" < /dev/null > "$folder/output" 2>&1 ||
        fail "The certificates in the login keychain could not be listed."
    for kind in Application Installer; do
        setting="SIGN_$(tr '[:lower:]' '[:upper:]' <<< "$kind")"
        wanted="${!setting:-}"
        found="$(grep -oE "[0-9A-F]{40} \"Developer ID $kind: .*\"" "$folder/output" | sort -u)" || found=""
        [[ -n "$found" ]] || fail "The login keychain has no valid Developer ID $kind certificate with its key."
        if [[ -n "$wanted" ]]; then
            # Only a whole number, because grep takes it as a pattern.
            [[ "$wanted" =~ ^[0-9A-F]{40}$ ]] && found="$(grep "^$wanted " <<< "$found")" || fail "$setting names no valid Developer ID $kind certificate with its key."
        elif [[ "$found" == *$'\n'* ]]; then
            while read -r hash _; do
                end="$(certificate "$hash" | openssl x509 -noout -enddate)" || end="=unknown"
                echo "$hash, valid until ${end#*=}"
            done <<< "$found"
            fail "There are several valid Developer ID $kind certificates. Add the one to use, usually the newest, to the command: $setting=…"
        fi
        team="$(sed -nE 's/.*\(([A-Z0-9]{10})\)"$/\1/p' <<< "$found")"
        [[ -n "$team" && "${other:-$team}" == "$team" ]] || fail "The two certificates belong to different teams."
        other="$team"
        if [[ $kind == Application ]]; then application="${found%% *}"; else installer="${found%% *}"; fi
    done
}
# Usage: certificate SHA-1   Prints it from the list.
certificate() { sed -n "/^SHA-1 hash: $1/,/^-----END/p" "$folder/certificates"; }
# Usage: is_own SIGNED   After own_identities. Returns 1 for another certificate, and 2 if there is no answer.
is_own() {
    local sum found
    sum="$(certificate "$installer" | openssl x509 -noout -fingerprint -sha256 | sed 's/.*=//' | tr -d ':')" || sum=""
    limited pkgutil --check-signature "$1" < /dev/null > "$folder/signature" || true
    found="$(tr -d ' \n' < "$folder/signature" | grep -oE "SHA256Fingerprint:[0-9A-F]{64}")" || found=""
    [[ -n "$sum" && -n "$found" ]] || { echo "macOS did not say which certificate the package was signed with."; return 2; }
    [[ "$found" == *":$sum"* ]] || { echo "The package was signed with another certificate."; return 1; }
}
# Usage: has_sum FILE CHECKSUM WHAT
has_sum() { [[ "$(shasum -a 256 "$1" | cut -d ' ' -f 1)" == "$2" ]] || fail "The package is not the one that was $3."; }

sign() {
    local what="$1" package="$2" signed="$3" machine="${4-none}" expected="${5:-}" timestamp=--timestamp
    # The test can also run in our virtual Mac, but a release is signed only on GitHub's own machine.
    { [[ "${GITHUB_JOB:-}" != sign || "$machine" == github-hosted ]] && { [[ "$machine" == none ]] || "$scripts/throwaway-mac.sh" "$machine"; }; } ||
        fail "This needs github-hosted, and GitHub's own machine."
    [[ "${SIGN_WITHOUT_TIMESTAMP:-}" != yes ]] || timestamp=--timestamp=none
    local signing_pause trustd_pause attempt="$folder/attempt/file" refused="" sum toc
    signing_pause="$(seconds SIGNING_PAUSE 10s)"
    trustd_pause="$(seconds TRUSTD_PAUSE 2s)"
    [[ ! -e "$signed" ]] || fail "$signed exists already."
    start
    if [[ $here == yes ]]; then
        own_identities
        refused=" If you clicked Deny or did not answer within $SIGNING_LIMIT, start again."
        # A copy, because another program could change the file between the look at it and the signing.
        cp "$package" "$folder/built.pkg"
        package="$folder/built.pkg"
        has_sum "$package" "$expected" built
    else
        open_keychain
    fi

    umask 022
    local parts="$folder/product/gather-windows.pkg" root="$folder/root" path=./usr/local/bin/gather-windows
    pkgutil --expand "$package" "$folder/product"
    mkdir "$root"
    (cd "$root" && gunzip -c "$parts/Payload" | cpio -idm --quiet)
    [[ $here == no ]] || echo 'First the program: "codesign" asks for the key of your Developer ID Application certificate.'
    signature "$root/$path" "${CODESIGN:-codesign}" --force --options runtime "$timestamp" \
        --identifier works.summitcode.omnispacewm.gather-windows --keychain "$signing_keychain" --sign "$application" "$attempt" ||
        fail "The program could not be signed.$refused"
    mv -f "$attempt" "$root/$path"

    # The package again, as make-package.sh does it. Only the program and its size and checksum are new.
    # PackageInfo keeps the size before signing, which macOS uses only to see whether there is enough space.
    local size
    read -r sum size _ < <(cksum "$root/$path")
    lsbom "$parts/Bom" | awk -F '\t' -v OFS='\t' -v path="$path" -v size="$size" -v sum="$sum" \
        '$1 == path { $4 = size; $5 = sum } { print }' > "$folder/list"
    rm "$parts/Bom" "$parts/Payload"
    mkbom -i "$folder/list" "$parts/Bom"
    (cd "$root" && find . | sort | cpio -o --quiet --format odc -R 0:0 | gzip -9n) > "$parts/Payload"
    "$scripts/flatten-package.sh" "$folder/product" "$folder/unsigned.pkg"
    if [[ "$what" == program ]]; then
        mv "$folder/unsigned.pkg" "$signed"
        return
    fi

    [[ $here == no ]] || echo 'Then the package: "productsign" asks for the key of your Developer ID Installer certificate.'
    signature "" "${PRODUCTSIGN:-productsign}" "$timestamp" --keychain "$signing_keychain" --sign "$installer" \
        "$folder/unsigned.pkg" "$attempt" || fail "The package could not be signed.$refused"
    # Only a warning for productsign, but macOS can refuse such a package later.
    ! grep -qi "unable to build chain" "$folder/output" || fail "The signature of the package lacks a certificate up to Apple's root."
    if [[ $here == yes ]]; then
        # productsign does not say so if several certificates fit.
        is_own "$attempt"
        toc="$(xar --dump-toc=- -f "$attempt")" && [[ "$toc" != *"<user>"* ]] || fail "The signed package names the account of this Mac."
        shasum -a 256 "$attempt" | cut -d ' ' -f 1 >&3
    fi
    mv "$attempt" "$signed"
    echo "Signed the program and the package."
    [[ $here == no ]] || printf '%s\n' "If macOS asks to use a key from now on, click Deny." \
        'If it did not ask for both keys, one of them can be used without a question. See "The Keys" in docs/releasing.md.'
}

# Sets the options that say who asks Apple.
log_in() {
    if [[ $here == yes ]]; then
        login=(--keychain-profile "${NOTARY_PROFILE:-omnispacewm-notary}")
        start
        return
    fi
    [[ -n "${NOTARY_KEY_P8:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]] || fail "The key for Apple or one of its IDs is missing."
    start
    # The two IDs only name the key and are useless without it. notarytool takes them in no other way.
    login=(--key "$folder/notary.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
    printf '%s\n' "$NOTARY_KEY_P8" > "$folder/notary.p8"
    unset NOTARY_KEY_P8 NOTARY_KEY_ID NOTARY_ISSUER_ID
}

ready() {
    local name
    # Before a key is used. The defaults do not matter here.
    for name in SIGNING_PAUSE NOTARY_SUBMIT NOTARY_WAIT NOTARY_ANSWER NOTARY_PAUSE STAPLE_PAUSE; do seconds "$name" 1m > /dev/null; done
    log_in
    own_identities
    # With the limit for a person, because macOS can ask to unlock the login keychain.
    limited xcrun notarytool history "${login[@]}" --output-format json < /dev/null > "$folder/answer" 2>&1 ||
        { cat "$folder/answer"; fail "Apple's answer is above. The profile \"${login[1]}\" may be missing or refused, or the login keychain is locked. See docs/releasing.md."; }
}

notarize() {
    local package="$1" signed="$1" expected="${2:-}" kept="${3:-}" record="${4:-}" own=0 sum id status try submit_limit wait_limit answer_limit ask_pause pause end left
    submit_limit="$(seconds NOTARY_SUBMIT 10m)"
    wait_limit="$(seconds NOTARY_WAIT 30m)"
    answer_limit="$(seconds NOTARY_ANSWER 1m)"
    ask_pause="$(seconds NOTARY_PAUSE 15s)"
    pause="$(seconds STAPLE_PAUSE 15s)"
    # Words, not one name.
    local notarytool=(${NOTARYTOOL:-xcrun notarytool}) stapler=(${STAPLER:-xcrun stapler})
    log_in
    if [[ $here == yes ]]; then
        own_identities
        # A copy, as before the signing, and already beside its last place. The name stays, because Apple's list shows it.
        mkdir "$kept.new"
        package="$kept.new/$(basename "$signed")"
        waiting="$package"
        cp "$signed" "$package"
        has_sum "$package" "$expected" signed
    fi

    within "$submit_limit" "${notarytool[@]}" submit "$package" "${login[@]}" --output-format json < /dev/null > "$folder/answer" ||
        { cat "$folder/answer"; fail "The package could not be sent to Apple in time, or Apple refused to take it."; }
    id="$(jq -r .id "$folder/answer")"
    [[ "$id" =~ ^[0-9a-fA-F-]{36}$ ]] || fail "Apple gave no number for the submission."
    echo "Sent to Apple as $id. Waiting up to ${NOTARY_WAIT:-30m}."
    # A lost connection ends notarytool's own wait early, so it starts again until the time is over.
    # One more, because these are whole seconds.
    end=$(($(now) + wait_limit + 1))
    while true; do
        left=$((end - $(now)))
        status=""
        if ((left > 0)); then
            # Its exit status is not used, because it does not tell a refusal from a wait that was too short.
            # It ends by itself after the wait. If it hangs, it gets the time of one more answer.
            within $((left + answer_limit)) "${notarytool[@]}" wait "$id" "${login[@]}" --timeout "${left}s" \
                --output-format json < /dev/null > "$folder/answer" || true
            cat "$folder/answer"
            status="$(jq -r '.status // empty' "$folder/answer" 2> /dev/null)" || status=""
            [[ -z "$status" || "$status" == "In Progress" ]] || break
        fi
        status=""
        if within "$answer_limit" "${notarytool[@]}" info "$id" "${login[@]}" --output-format json < /dev/null > "$folder/answer"; then
            status="$(jq -r '.status // empty' "$folder/answer")" || status=""
        fi
        [[ -z "$status" || "$status" == "In Progress" ]] || break
        left=$((end - $(now)))
        ((left > 0)) || break
        echo "No result yet. Asking again."
        background sleep $((left < ask_pause ? left : ask_pause))
    done
    [[ -n "$status" ]] || fail "Apple did not say what became of $id."
    [[ "$status" != "In Progress" ]] || fail "Apple had no result after ${NOTARY_WAIT:-30m}. Start again later, or make NOTARY_WAIT longer."
    within "$answer_limit" "${notarytool[@]}" log "$id" "${login[@]}" < /dev/null > "$folder/log" || echo "Apple's log could not be read."
    rm -f "$folder/notary.p8"
    if [[ "$status" != Accepted ]]; then
        cat "$folder/log"
        fail "Apple did not accept the package: $status. Its log is above."
    fi
    jq -r '.issues // [] | .[] | "Apple accepted it, but says: \(.severity): \(.path): \(.message)"' "$folder/log" || true
    # Apple's servers can need a moment before they give out the answer.
    for ((try = 1; ; try++)); do
        ! within "$answer_limit" "${stapler[@]}" staple "$package" < /dev/null || break
        ((try < STAPLE_TRIES)) || fail "Apple accepted the package, but its answer could not be attached."
        background sleep "$pause"
    done
    if [[ $here == yes ]]; then
        # Ctrl-C does not come between the package and its record any more.
        trap '' INT TERM HUP
        # Without an answer, the package is kept, and the next start asks again before the upload.
        is_own "$package" || own=$?
        [[ $own != 1 ]] || exit 1
        waiting=""
        { sum="$(shasum -a 256 "$package" | cut -d ' ' -f 1)" && echo "$record $sum" > "$kept.new/record.txt" && mv "$kept.new" "$kept"; } ||
            fail "Apple accepted the package, but it could not be kept with its record. It is here: $package"
        [[ $own == 0 ]] || exit 1
        echo "$sum" >&3
    fi
    echo "Apple accepted the package, and the answer is attached."
}

case "${1:-}" in
    sign | program) sign "$@" ;;
    sign-here) sign "$1" "$2" "$3" none "${4:?}" ;;
    own-here) start; own_identities; is_own "$2" ;;
    notarize) notarize "$2" ;;
    notarize-here) notarize "$2" "${3:?}" "${4:?}" "${5:?}" ;;
    ready-here) ready ;;
    clean) clean ;;
    *) fail "Unknown command: ${1:-none}" ;;
esac
