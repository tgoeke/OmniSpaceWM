#!/bin/bash
set -euo pipefail

repository="tgoeke/OmniSpaceWM"

usage() {
  cat <<'USAGE'
Usage: open-pull-request.sh --base BRANCH --head BRANCH --title TEXT --body-file FILE

Opens a pull request in tgoeke/OmniSpaceWM, and nowhere else. It never merges.
Run it in the folder of the repository or worktree that has the change.

  --base BRANCH     where the change goes: dev, ospark, osrec, config or docs.
                    main is allowed only with "--head dev"
  --head BRANCH     the pushed branch with the change, by its name on GitHub
  --title TEXT      the title
  --body-file FILE  the text. .github/pull_request_template.md shows its parts
  --repo NAME       optional, and only tgoeke/OmniSpaceWM is accepted

It stops if the text has only headings and comments, if there are uncommitted
changes or an unfinished rebase, if GitHub does not have the newest commit of
the branch, or if the title, the text or the name of the branch has private
details: home folder paths, planning numbers, e-mail addresses or home network
addresses.

Exit status:
  0  the pull request is open
  1  it was refused, or gh failed
  2  wrong arguments
USAGE
}

refuse() {
  printf 'No pull request was opened: %s\n' "$*" >&2
  exit 1
}

wrong() {
  printf '%s\nRun "open-pull-request.sh --help" for the arguments.\n' "$*" >&2
  exit 2
}

base="" head="" title="" file="" target="$repository"
while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    --base | --head | --title | --body-file | --repo)
      [ "$#" -ge 2 ] || wrong "$1 needs a value."
      case "$1" in
        --base) base="$2" ;;
        --head) head="$2" ;;
        --title) title="$2" ;;
        --body-file) file="$2" ;;
        --repo) target="$2" ;;
      esac
      shift 2
      ;;
    *) wrong "Unknown argument: $1" ;;
  esac
done
[ -n "$base" ] || wrong "--base is missing."
[ -n "$head" ] || wrong "--head is missing."
[ -n "$file" ] || wrong "--body-file is missing."
[[ "$title" == *[![:space:]]* ]] || wrong "--title is missing or empty."
[[ "$title" != *[[:cntrl:]]* ]] || wrong "The title must be one line."

[ "$target" = "$repository" ] || refuse "the target must be $repository, not $target."
case "$base" in
  dev | ospark | osrec | config | docs) ;;
  main) [ "$head" = dev ] || refuse "only dev goes into main." ;;
  *) refuse "$base is not a branch that takes pull requests." ;;
esac
case "$head" in
  dev) [ "$base" = main ] || refuse "dev goes only into main." ;;
  main | orig | ospark | osrec | config | docs) refuse "$head is not a branch for a change. Make a branch of its own." ;;
esac
[[ "$head" =~ ^[A-Za-z0-9] ]] && git check-ref-format "refs/heads/$head" || refuse "$head is not a valid branch name."

[ -f "$file" ] && [ -r "$file" ] || refuse "$file cannot be read."
body="$(cat -- "$file")"
[[ "$body" == *[![:space:]]* ]] || refuse "$file is empty."
if ! /usr/bin/perl -0777 -ne 's/<!--.*?-->//gs; s/^ {0,3}#{1,6}(?:[ \t\r].*)?$//gm;
    s/^(?:.*\S.*\n)? {0,3}(?:=+|-+)[ \t\r]*$//gm; exit !/\S/' <<< "$body"; then
  refuse "$file has only headings and comments. Fill in its parts."
fi

# Names the kind and the place of each private detail, never the detail itself.
private_details() {
  printf '%s\n' "$2" | WHERE="$1" /usr/bin/perl -ne '
    BEGIN {
      # Names of branches often leave out the dot of a number.
      $dot = $ENV{WHERE} eq "the name of the branch" ? qr/[._-]?/ : qr/\./;
      $octet = qr/(?:25[0-5]|2[0-4]\d|1?\d?\d)/;
      @kinds = (
        ["a home folder path", qr{[/\\]+(?:Users|home)[/\\]+[^/\\\s]|-Users-\w|(?<![\w~/.])~[a-z_][\w.-]*/}i],
        ["a planning number", qr/(?<![A-Za-z0-9])S\d{1,2}[A-Z]?$dot\d{2}(?!\d)/i],
        ["an e-mail address", qr/[\w.%+"-]\@(?:[\w-]+\.)+[A-Za-z]{2,}/],
        ["a home network address", qr/(?<![\d.])(?:
            10\.$octet | 192\.168 | 169\.254 | 172\.(?:1[6-9]|2\d|3[01]) | 100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])
          )\.$octet\.$octet(?!\.?\d)/x],
        ["a home network address", qr/(?<!\w)(?:fe[89ab][0-9a-f]|f[cd][0-9a-f]{2}):[0-9a-f]{0,4}:/i],
        ["a home network address", qr/(?<!\w)[0-9a-f]{2}([:-])(?:[0-9a-f]{2}\1){4}[0-9a-f]{2}(?![\w:])/i],
        ["a home network address", qr/(?<![\w.-])(?:[\w-]+\.)+(?:local|lan|home|home\.[\w-]+(?:\.[\w-]+)*)(?![\w-]|\.\w)/i],
      );
    }
    for $kind (@kinds) {
      $found{$kind->[0]} //= $. if $_ =~ $kind->[1];
    }
    END { print "  $found{$_}: $_ in $ENV{WHERE}\n" for sort keys %found }
  ' | sed -E 's/^  ([0-9]+): (.*)$/  \2, line \1/'
}
details="$(
  private_details "the title" "$title" &&
    private_details "the text" "$body" &&
    private_details "the name of the branch" "$head"
)" || refuse "the search for private details failed."
[ -z "$details" ] || refuse "it would show private details to everyone:
$details"

top="$(git rev-parse --show-toplevel 2>/dev/null)" || refuse "this folder is not in a Git repository."
addresses="$(git -C "$top" config --get-all remote.origin.url)" || refuse "this repository has no remote named origin."
while IFS= read -r address; do
  case "${address%.git}" in
    "git@github.com:$repository" | "ssh://git@github.com/$repository" | "https://github.com/$repository") ;;
    *) refuse "origin of this repository is not $repository." ;;
  esac
done <<< "$addresses"

# The local repositories share one on GitHub, so each has only the branches that belong to it.
belongs="$(git -C "$top" for-each-ref --format='%(upstream)' refs/heads)"
grep -Fxq "refs/remotes/origin/$base" <<< "$belongs" ||
  refuse "no local branch here follows $base on GitHub. Run it in the repository that belongs to $base."

branch="$(git -C "$top" for-each-ref --format='%(upstream) %(refname)' refs/heads |
  awk -v name="refs/heads/$head" -v upstream="refs/remotes/origin/$head" '$NF == name || $1 == upstream { print $NF }')"
# A branch for a change can follow dev, so a local dev is the only one that counts.
if [ "$head" = dev ] && grep -Fxq refs/heads/dev <<< "$branch"; then branch=refs/heads/dev; fi
[ -n "$branch" ] || refuse "there is no local branch for $head here."
[[ "$branch" != *$'\n'* ]] || refuse "more than one local branch belongs to $head:
${branch//refs\/heads\//  }"

# GH_REPO and GH_HOST could name another target.
unset GH_REPO
export GH_HOST=github.com GH_PROMPT_DISABLED=1
# Git can send a question for origin to another address, so gh asks the repository by name.
answer="$(gh api graphql -f base="refs/heads/$base" -f head="refs/heads/$head" -f query='
  query($base: String!, $head: String!) {
    repository(owner: "tgoeke", name: "OmniSpaceWM") {
      base: ref(qualifiedName: $base) { target { oid } }
      head: ref(qualifiedName: $head) { target { oid } }
    }
  }' --jq '.data.repository | "\(.base.target.oid // "none") \(.head.target.oid // "none")"')" ||
  refuse "GitHub did not name the commits of the branches."
read -r base_commit pushed <<< "$answer"
[ "$base_commit" != none ] || refuse "GitHub has no branch $base."
[ "$pushed" != none ] || refuse "$head is not on GitHub. Push it first."

# During a rebase, Git does not name the branch in its list of worktrees.
folder="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir)"
! grep -Fxqs "$branch" "$folder"/{,worktrees/*/}rebase-{merge,apply}/head-name ||
  refuse "a rebase of $head is not finished."

clean() {
  local changes
  changes="$(git -C "$1" status --porcelain --untracked-files=normal)" || refuse "Git could not look for uncommitted changes."
  [ -z "$changes" ] || refuse "there are uncommitted changes${2:-}."
}
clean "$top"
other="$(git -C "$top" worktree list --porcelain |
  awk -v branch="branch $branch" '/^worktree / { folder = substr($0, 10) } $0 == branch { print folder }')"
[ -z "$other" ] || [ "$other" = "$top" ] || clean "$other" " in the worktree of $head"

# Read last, so that a commit made during the checks counts.
commit="$(git -C "$top" rev-parse --verify "$branch^{commit}")"
[ "$pushed" = "$commit" ] ||
  refuse "$head is at ${commit:0:9} here and at ${pushed:0:9} on GitHub. Push or pull first."

printf '%s\n' "$body" |
  gh pr create --repo "$repository" --base "$base" --head "$head" --title "$title" --body-file - || {
  echo "gh failed. Its message is above. The pull request may be open anyway: look on GitHub before you try again." >&2
  exit 1
}
