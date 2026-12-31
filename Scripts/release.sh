#!/bin/bash -p
# Makes a release of gather-windows on the owner's own Mac: builds it, signs it, has Apple notarize it, and makes a draft
# release. Only a person in a terminal window can start it, and nothing here publishes. See docs/releasing.md.
# Usage: release.sh TAG   or: make release TAG=tools-v0.1.0
#
# From this folder, only this script and plain-git.sh run, and only if no file differs from the commit. Everything else comes
# from a new clone of the tag, in a private folder.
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

folder="" kept="" name="" notarized=no
# The notarized package stays until the draft is made. sign-package.sh puts it there together with its record.
cleanup() {
    trap '' INT TERM HUP
    [[ -n "$folder" ]] || return 0
    if [[ "$notarized" == yes && -e "$kept" ]]; then
        echo "The signed package is kept: $kept/$name"
        echo "To go on without signing it again, run \"make release TAG=$tag\" again."
    fi
    rm -rf "${folder:?}" || echo "Delete this folder by hand: $folder" >&2
}

# Usage: forget FOLDER   Deletes the package and its record. The folder stays if something else is in it.
forget() { [[ ! -e "$1" ]] || { rm -f "$1/$name" "$1/record.txt" && rmdir "$1"; }; }

# In a function, so that Bash has read all of it before a file changes.
main() {
    local here changes version commit state record word answer built built_sum signed signed_sum
    tag="${1:-}"
    [[ "$tag" =~ ^tools-v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail 'Name the tag, such as "make release TAG=tools-v0.1.0".'
    [[ -z "${GITHUB_ACTIONS:-}${RUNNER_ENVIRONMENT:-}" ]] || fail "This is not for a machine of GitHub."
    [[ -t 0 && -t 1 ]] || fail "Run this yourself in a terminal window. It uses your keys."
    here="$(cd "$(dirname "$0")/.." && pwd -P)"
    # plain-git.sh runs only after this look at the folder, but the settings of Git could start a program already now.
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
    changes="$(git -c core.fsmonitor=false -C "$here" status --porcelain --untracked-files=no)" && commit="$(git -C "$here" rev-parse HEAD)" ||
        fail "Git could not read this folder."
    [[ -z "$changes" ]] || fail "These files differ from the commit. Undo the changes, or commit them for a new version:"$'\n'"$changes"
    # Without the settings of the developer, which could change what is cloned.
    source "$here/Scripts/plain-git.sh"
    export GITHUB_REPOSITORY="${RELEASE_REPOSITORY:-tgoeke/OmniSpaceWM}"

    answer="$(xcodebuild -version)" || fail "$xcode is needed."
    [[ "${answer%%$'\n'*}" == "$xcode" ]] || fail "$xcode is needed, and not ${answer%%$'\n'*}."

    # One release at a time, from whichever folder. macOS drops the lock when this script ends, however it ends.
    state="$HOME/Library/Application Support/works.summitcode.omnispacewm/release"
    (umask 077 && mkdir -p "$state")
    exec 9> "$state/lock"
    lockf -s -t 0 9 || fail "Another release is running on this Mac."

    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    folder="$(mktemp -d)"
    cd "$folder"
    git -c advice.detachedHead=false clone -q --single-branch --branch "$tag" "https://github.com/$GITHUB_REPOSITORY.git" source 9>&- ||
        fail "The tag $tag could not be downloaded from GitHub."
    cd source
    [[ "$(git rev-parse HEAD)" == "$commit" ]] ||
        fail "This folder is not on the commit of $tag. Run \"git switch --detach $tag\", then start again."
    Scripts/check-release.sh "$tag"
    Scripts/check-tested.sh "$commit"

    version="$(< VERSION)"
    name="gather-windows-$version.pkg"
    kept="$state/${name%.pkg}"
    record="$GITHUB_REPOSITORY $tag $commit"
    word=sign
    # Both are complete, but could not be put in their place. The checks of a kept package follow.
    [[ -e "$kept" || ! -s "$kept.new/$name" || ! -s "$kept.new/record.txt" ]] || mv "$kept.new" "$kept"
    if [[ -e "$kept/$name" && -e "$kept/record.txt" ]]; then
        word=upload
        answer="$(< "$kept/record.txt")"
        signed_sum="${answer##* }"
        [[ "$answer" == "$record $signed_sum" ]] ||
            fail "The kept package is not from this commit. Delete this folder, then start again: $kept"
    else
        answer="$(find "$kept" "$kept.new" -mindepth 1 ! -name "$name" ! -name record.txt 2> /dev/null)" || true
        [[ -z "$answer" ]] || fail "Move these files to another folder, then start again:"$'\n'"$answer"
    fi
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

    # A Mac that falls asleep could lose the answer of Apple.
    caffeinate -i -w $$ < /dev/null > /dev/null 2>&1 9>&- &
    signed="$folder/signed/$name"
    mkdir "$folder/signed"
    export SIGNING_FOLDER="$folder/signing-keys"
    if [[ $word == upload ]]; then
        cp "$kept/$name" "$signed"
        [[ "$(sum "$signed")" == "$signed_sum" ]] ||
            fail "The kept package is not the one that was notarized. Delete this folder, then start again: $kept"
        Scripts/sign-package.sh own-here "$signed" ||
            fail "Nothing was uploaded. Delete this folder only if the package is not yours: $kept"
        # The record could name this commit for an older package of the owner.
        pkgutil --expand-full "$signed" "$folder/content"
        [[ "$(Scripts/built-from.sh "$folder/content/gather-windows.pkg/Payload/usr/local/bin/gather-windows")" == "$version (commit ${commit:0:9})" ]] ||
            fail "The kept package is not from this commit. Delete this folder, then start again: $kept"
        notarized=yes
    else
        Scripts/sign-package.sh ready-here
        # Each step gives the checksum of its result to the next one, through 3.
        # A program that the build leaves running does not get the lock.
        { built_sum="$(Scripts/make-package.sh --checksum 3>&1 >&4 4>&- 9>&-)"; } 4>&1
        built="$PWD/.build/package/$name"
        # The tests ran in the virtual Mac, so nothing is started here.
        Scripts/check-package-contents.sh "$built" "$version (commit ${commit:0:9})" --not-started
        printf '\nmacOS now asks for two keys. Enter the password of your login keychain and click Allow, never Always Allow.\n'
        # What was typed during the build does not count.
        perl -MPOSIX -e 'tcflush(0, TCIFLUSH) or die "The terminal does not answer: $!\n"'
        printf 'Press Return when you are ready: '
        read -r answer || fail "Nothing was signed."
        # Again, because the answers and the build can take long.
        Scripts/check-release.sh "$tag"
        Scripts/check-tested.sh "$commit"
        { signed_sum="$(Scripts/sign-package.sh sign-here "$built" "$signed" "$built_sum" 3>&1 >&4)"; } 4>&1
        [[ "$(sum "$built")" == "$built_sum" ]] || fail "The package is not the one that was built."
        Scripts/compare-packages.sh "$built" "$signed"
        forget "$kept"
        forget "$kept.new"
        notarized=yes
        { signed_sum="$(Scripts/sign-package.sh notarize-here "$signed" "$signed_sum" "$kept" "$record" 3>&1 >&4)"; } 4>&1
        signed="$kept/$name"
    fi
    # The package is kept now. The next start repeats these checks before the upload.
    Scripts/check-signed-package.sh "$signed"
    # The wait for Apple can be long, and a newer check of the commit can have failed.
    Scripts/check-tested.sh "$commit"
    Scripts/draft-release.sh "$tag" "$commit" "$signed" "$signed_sum"
    notarized=no
    forget "$kept" 2> /dev/null || echo "Other files are left in this folder: $kept"
    echo "Now test and publish it. See docs/releasing.md."
}

main "$@"
exit
