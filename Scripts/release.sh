#!/bin/bash -p
# Makes a release of gather-windows on the owner's own Mac: builds it, signs it, has Apple notarize it, and makes a draft
# release. Only a person in a terminal window can start it, and nothing here publishes. See docs/releasing.md.
# Usage: release.sh TAG   or: make release TAG=tools-v0.1.0
#
# After the confirmation, everything comes from a new clone of the tagged commit, also the scripts that run beside the keys:
# that commit is what the person confirms. This folder could have changes that nobody looked at, so its scripts must be the
# same, or nothing starts.
#
# SIGN_APPLICATION, SIGN_INSTALLER   SHA-1 of the certificate to use, if there are several valid ones.
# NOTARY_PROFILE, SIGNING_LIMIT and the waits for Apple: see sign-package.sh.
# RELEASE_REPOSITORY                 Default: tgoeke/OmniSpaceWM
set -euo pipefail
# Only these variables go on. Others, such as SWIFT_EXEC, BASH_ENV or a function of the shell, could change what is built.
# For the same reason, Bash runs with -p here.
allowed="HOME USER LOGNAME SHELL TERM TMPDIR LANG LC_ALL PATH PWD OLDPWD SHLVL _ GH_TOKEN GITHUB_ACTIONS RUNNER_ENVIRONMENT"
allowed+=" RELEASE_REPOSITORY SIGN_APPLICATION SIGN_INSTALLER SIGNING_LIMIT SIGNING_PAUSE"
allowed+=" NOTARY_PROFILE NOTARY_SUBMIT NOTARY_WAIT NOTARY_ANSWER NOTARY_PAUSE STAPLE_TRIES STAPLE_PAUSE"
drop=()
while IFS= read -r -d '' entry; do
    [[ " $allowed " == *" ${entry%%=*} "* ]] || drop+=(-u "${entry%%=*}")
done < <(/usr/bin/env -0)
[[ ${#drop[@]} == 0 ]] || exec /usr/bin/env "${drop[@]}" "$0" "$@"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
xcode="Xcode 27.3"

fail() {
    echo "$1" >&2
    exit 1
}

sum() { shasum -a 256 "$1" | cut -d ' ' -f 1; }

folder="" kept="" signed="" checked=no
# The signed package stays if only the upload is missing. Another Ctrl-C does not stop this.
cleanup() {
    trap '' INT TERM HUP
    [[ -n "$folder" ]] || return 0
    if [[ "$checked" == yes ]]; then
        if ! { mkdir -p "$(dirname "$kept")" && mv -f "$signed" "$kept"; }; then
            echo "The signed package could not be moved. It is still here: $signed" >&2
            return
        fi
        echo "The draft is not finished. The signed package is kept: $kept"
        echo "Start again with \"make release TAG=$tag\". Only the upload is done again."
    fi
    rm -rf "${folder:?}" || echo "Delete this folder by hand: $folder" >&2
}

# In a function, so that Bash has read all of it before a file changes.
main() {
    local here version commit name word answer built built_sum signed_sum
    tag="${1:-}"
    [[ -n "$tag" ]] || fail 'Name the tag, such as "make release TAG=tools-v0.1.0".'
    [[ -z "${GITHUB_ACTIONS:-}${RUNNER_ENVIRONMENT:-}" ]] || fail "This is not for a machine of GitHub."
    [[ -t 0 && -t 1 ]] || fail "Run this yourself in a terminal window. It uses your keys."
    here="$(cd "$(dirname "$0")/.." && pwd -P)"
    cd "$here"
    export GITHUB_REPOSITORY="${RELEASE_REPOSITORY:-tgoeke/OmniSpaceWM}"
    # Without the settings of the developer, which could change what is cloned.
    source Scripts/plain-git.sh

    answer="$(xcodebuild -version)" || fail "$xcode is needed."
    [[ "${answer%%$'\n'*}" == "$xcode" ]] || fail "$xcode is needed, and not ${answer%%$'\n'*}."
    Scripts/check-release.sh "$tag"
    version="$(< VERSION)"
    commit="$(git rev-parse HEAD)"
    Scripts/check-tested.sh "$commit"

    name="gather-windows-$version.pkg"
    kept="$here/.build/signed-package/$name"
    word=sign
    [[ ! -e "$kept" ]] || word=upload
    printf '\ngather-windows %s\nTag:    %s\nCommit: %s\n\n' "$version" "$tag" "$commit"
    if [[ $word == sign ]]; then
        echo "This builds, signs and notarizes it on this Mac, and makes a draft release. It is not published."
    else
        echo "It is already signed and notarized. This makes the draft release. It is not published."
    fi
    echo "Scripts of this commit run under your account. Look at its changes first:"
    printf 'https://github.com/%s/commits/%s\n\n' "$GITHUB_REPOSITORY" "$commit"
    printf 'Type "%s %s" to go on: ' "$word" "$version"
    IFS= read -r answer || answer=""
    [[ "$answer" == "$word $version" ]] || fail "Nothing was built or signed."

    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    # A Mac that falls asleep could lose the answer of Apple.
    caffeinate -i -w $$ < /dev/null > /dev/null 2>&1 &
    folder="$(mktemp -d)"
    git clone -q --no-checkout --single-branch --branch ospark "https://github.com/$GITHUB_REPOSITORY.git" "$folder/source" ||
        fail "The commit could not be downloaded from GitHub."
    git -C "$folder/source" checkout -q --detach "$commit"
    [[ "$(git -C "$folder/source" rev-parse HEAD)" == "$commit" ]] || fail "Another commit was downloaded."
    diff -rq -x .DS_Store Scripts "$folder/source/Scripts" ||
        fail "The scripts in this folder are not those of the tagged commit. Undo the changes, then start again."
    cd "$folder/source"

    signed="$folder/signed/$name"
    mkdir "$folder/signed"
    export SIGNING_FOLDER="$folder/signing-keys"
    if [[ $word == upload ]]; then
        cp "$kept" "$signed"
        # Before the checks, so that they are about the file that is uploaded.
        signed_sum="$(sum "$signed")"
        # Anyone can write the commit into a program, but only the owner has this certificate.
        Scripts/sign-package.sh own-here "$signed" ||
            fail "Nothing was uploaded. If this package is not yours, delete it, then start again: $kept"
        pkgutil --expand-full "$signed" "$folder/content"
        [[ "$(Scripts/built-from.sh "$folder/content/gather-windows.pkg/Payload/usr/local/bin/gather-windows")" == "$version (commit ${commit:0:9})" ]] ||
            fail "The signed package is not from this commit. Delete it, then start again: $kept"
    else
        Scripts/sign-package.sh ready-here
        Scripts/make-package.sh
        built="$PWD/.build/package/$name"
        # Before the package is opened.
        built_sum="$(sum "$built")"
        # The tests ran in the virtual Mac, so nothing is started here.
        Scripts/check-package-contents.sh "$built" "$version (commit ${commit:0:9})" --not-started
        printf '\nmacOS now asks for two keys. Enter the password of your login keychain and click Allow, never Always Allow.\n'
        printf 'Press Return when you are ready: '
        read -r answer || fail "Nothing was signed."
        # Again, because the answers and the build can take long.
        Scripts/check-release.sh "$tag"
        Scripts/check-tested.sh "$commit"
        Scripts/sign-package.sh sign-here "$built" "$signed" "$built_sum"
        Scripts/sign-package.sh notarize-here "$signed"
        signed_sum="$(sum "$signed")"
        Scripts/compare-packages.sh "$built" "$signed"
    fi
    Scripts/check-signed-package.sh "$signed"
    checked=yes
    Scripts/draft-release.sh "$tag" "$commit" "$signed" "$signed_sum"
    checked=no
    rm -f "$kept"
    echo "Now test and publish it. See docs/releasing.md."
}

main "$@"
exit
