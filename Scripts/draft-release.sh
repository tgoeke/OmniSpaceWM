#!/bin/bash
# Makes a draft release with the signed package. It never publishes, and never touches a release that exists.
# Until everything is in it, the title of the draft says that it is unfinished.
# Usage: draft-release.sh TAG COMMIT PACKAGE CHECKSUM   With GH_TOKEN, which may write, and GITHUB_REPOSITORY.
set -euo pipefail
tag="$1"
commit="$2"
package="$3"
checksum="$4"
version="${tag#tools-v}"
name="gather-windows-$version.pkg"
scripts="$(cd "$(dirname "$0")" && pwd)"
releases="repos/$GITHUB_REPOSITORY/releases"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT

fail() {
    echo "${GITHUB_ACTIONS:+::error::}$1"
    exit 1
}
sum() { shasum -a 256 "$1" | cut -d ' ' -f 1; }

[[ "$(basename "$package")" == "$name" ]] || fail "The package is named $(basename "$package"), and not $name."
[[ "$(sum "$package")" == "$checksum" ]] || fail "The package is not the one that was signed and checked."
sed -e "s/{{VERSION}}/$version/g" -e "s/{{CHECKSUM}}/$checksum/g" -e "s/{{COMMIT}}/$commit/g" \
    "$scripts/../Installer/release-notes.md" > "$folder/notes.md"
! grep -F '{{' "$folder/notes.md" || fail "The notes have a placeholder that nothing fills in."

"$scripts/release-state.sh" "$tag" "$commit"

unfinished="A draft named UNFINISHED may be left on the Releases page. Delete it, then start again."
made="$(jq -n --arg tag "$tag" --arg commit "$commit" --arg name "UNFINISHED, delete this draft: gather-windows $version" \
    '{tag_name: $tag, target_commitish: $commit, name: $name, draft: true, prerelease: true, make_latest: "false"}' |
    gh api -X POST "$releases" --input - --jq '"\(.id) \(.upload_url)"')" || fail "GitHub did not make the draft. $unfinished"
id="${made%% *}"
upload="${made#* }"
# Somebody could have published it meanwhile, and a published release is never changed.
published="The release for $tag is not a draft any more: something published it. Look at the Releases page now."
draft="$(gh api "$releases/$id" --jq .draft)" || fail "GitHub did not say whether the draft is still one. $unfinished"
[[ "$draft" == true ]] || fail "$published"
asset="$(gh api -X POST "${upload%%\{*}?name=$name" -H "Content-Type: application/octet-stream" \
    --input "$package" --jq .id)" || fail "The package was not uploaded. $unfinished"
gh api "$releases/assets/$asset" -H "Accept: application/octet-stream" > "$folder/$name" ||
    fail "The uploaded package could not be read back. $unfinished"
[[ "$(sum "$folder/$name")" == "$checksum" ]] || fail "GitHub has another file than the one that was uploaded. $unfinished"
# The tag or the branch could have moved meanwhile, and publishing uses the tag.
"$scripts/release-state.sh" "$tag" "$commit" --tag-only || fail "The tag or the branch changed, or could not be read. $unfinished"
drafts="$(gh api --paginate "$releases?per_page=100" --jq ".[] | select(.tag_name == \"$tag\") | \"\(.id) \(.draft)\"")" ||
    fail "GitHub did not list its releases. $unfinished"
[[ "$drafts" != "$id false" ]] || fail "$published"
[[ "$drafts" == "$id true" ]] || fail "There is not exactly one draft for $tag: something else made one meanwhile. $unfinished"
# Without its tag in this request, GitHub gives the draft a placeholder such as untagged-4d66.
# If the answer gets lost, the draft can be finished all the same, so GitHub is asked about it.
state='"\(.draft) \(.tag_name) \(.html_url) \(.name)"'
result="$(jq -n --arg tag "$tag" --arg commit "$commit" --arg name "gather-windows $version" --rawfile body "$folder/notes.md" \
    '{tag_name: $tag, target_commitish: $commit, name: $name, body: $body, draft: true, prerelease: true, make_latest: "false"}' |
    gh api -X PATCH "$releases/$id" --input - --jq "$state")" ||
    result="$(gh api "$releases/$id" --jq "$state")" ||
    fail "GitHub did not say whether the draft is finished. On the Releases page, one named \"gather-windows $version\" is. Delete one named UNFINISHED, then start again."
[[ "$result" == "true "* ]] || fail "$published"
[[ "$result" != *" UNFINISHED"* ]] || fail "The notes were not added. $unfinished"
[[ "$result" == "true $tag "* ]] || fail "The draft \"gather-windows $version\" does not have the tag $tag. Delete it, then start again."
result="${result#"true $tag "}"
echo "Made a draft, which only you can see: ${result%% *}"
