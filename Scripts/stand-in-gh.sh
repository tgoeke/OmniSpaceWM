#!/bin/bash
# GitHub for the tests of a release, in place of `gh`: a list of releases in the folder $FAKE. Like the real one, it hides
# drafts from a token that may not write. For check-release-scripts.sh and check-release-here.sh.
set -euo pipefail
[[ "$1" == api ]]
shift
method=GET filter=. input="" url=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -X) method="$2"; shift ;;
        --jq) filter="$2"; shift ;;
        --input) input="$2"; shift ;;
        -H) shift ;;
        --paginate) ;;
        *) url="$1" ;;
    esac
    shift
done
echo "$method $url" >> "$FAKE/calls"
[[ "$(cat "$FAKE/broken" 2> /dev/null)" != "$method $url" ]] || { echo "HTTP 500" >&2; exit 1; }
base="repos/$GITHUB_REPOSITORY"
all="$FAKE/releases"
save() { cat > "$all.new"; mv "$all.new" "$all"; }
case "$method $url" in
    "GET $base/commits/tags/"*)
        # The tag moves once the draft is there.
        [[ ! -e "$FAKE/moves" || "$(jq length "$all")" == 0 ]] || echo 1111111111 > "$FAKE/${url##*/}"
        jq -n --arg sha "$(cat "$FAKE/${url##*/}")" '{$sha}' ;;
    "GET $base/git/ref/heads/ospark")
        jq -n --arg sha "$(git -C "$FAKE/../origin" rev-parse --verify refs/heads/ospark)" '{object: {$sha}}' ;;
    "GET $base/compare/"*"..."*)
        # Git reads the first name as any branch or tag. The branch is rewritten once the draft is there.
        place="${url#*/compare/}"
        if [[ ! -e "$FAKE/rewritten" || "$(jq length "$all")" == 0 ]] &&
            git -C "$FAKE/../origin" merge-base --is-ancestor "${place#*...}" "${place%%...*}" 2> /dev/null; then
            echo '{"status": "behind"}'
        else
            echo '{"status": "diverged"}'
        fi ;;
    "GET $base/actions/workflows/check.yml/runs?head_sha="*"&event=push&branch=ospark&per_page=100") cat "$FAKE/runs" ;;
    "GET $base/releases?per_page=100")
        jq --arg token "$GH_TOKEN" 'map(select($token == "write" or (.draft | not)))' "$all" ;;
    "POST $base/releases")
        [[ "$GH_TOKEN" == write ]]
        # Another program changes the package meanwhile.
        [[ ! -e "$FAKE/exchanges" ]] || echo other > "$(cat "$FAKE/exchanges")"
        jq --slurpfile new <(cat) '. + [$new[0] + {id: (length + 1), assets: []}]' "$all" | save
        jq '.[-1] + {upload_url: "https://uploads.example/assets{?name,label}"}' "$all"
        # Somebody publishes it at once.
        [[ ! -e "$FAKE/publishes" ]] || jq '.[-1].draft = false' "$all" | save
        [[ ! -e "$FAKE/other" ]] || jq '. + [.[-1] + {id: 99}]' "$all" | save ;;
    "POST https://uploads.example/assets?name="*)
        [[ ! -e "$FAKE/hang-upload" ]] || { touch "$FAKE/waiting"; exec sleep 60; }
        cp "$input" "$FAKE/asset"; echo "${url#*=}" > "$FAKE/asset-name"; echo '{"id": 7}'
        jq --arg name "${url#*=}" '.[-1].assets = [{id: 7, $name}]' "$all" | save
        [[ ! -e "$FAKE/publishes-late" ]] || jq '.[-1].draft = false' "$all" | save ;;
    "GET $base/releases/assets/7") cat "$FAKE/asset"; cat "$FAKE/damage" 2> /dev/null || true ;;
    "GET $base/releases/"*) jq --argjson id "${url##*/}" '.[] | select(.id == $id) + {html_url: "https://example/draft"}' "$all" ;;
    "PATCH $base/releases/"*)
        [[ ! -e "$FAKE/publishes-last" ]] || { jq '.[-1].draft = false' "$all" | save; exit 1; }
        [[ ! -e "$FAKE/removes" ]] || jq '.[-1].assets = []' "$all" | save
        # The change does not arrive, and somebody changes the draft by hand.
        [[ ! -e "$FAKE/edits" ]] || { jq --slurpfile new "$FAKE/edits" '.[-1] += $new[0]' "$all" | save; exit 1; }
        # Without a tag in the request, a draft loses the one that it has.
        jq --slurpfile new <(cat) --argjson id "${url##*/}" \
            'map(if .id == $id then (if .draft then .tag_name = "untagged-4d66" else . end) + $new[0] else . end)' "$all" | save
        [[ ! -e "$FAKE/untagged" ]] || jq 'map(.tag_name = "untagged-4d66")' "$all" | save
        # The change arrives, but not the answer. With `always`, the next question gets none either.
        if [[ -e "$FAKE/lost-answer" ]]; then
            [[ "$(cat "$FAKE/lost-answer")" != always ]] || echo "GET $url" > "$FAKE/broken"
            exit 1
        fi
        jq --argjson id "${url##*/}" '.[] | select(.id == $id) + {html_url: "https://example/draft"}' "$all" ;;
    *) echo "unexpected: $method $url" >&2; exit 1 ;;
esac > "$FAKE/answer"
if [[ "$url" == */assets/7 ]]; then cat "$FAKE/answer"; else jq -r "$filter" "$FAKE/answer"; fi
