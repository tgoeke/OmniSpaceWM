#!/bin/bash
# Starts gather-windows with bad options, --help and --version only, so it reads and moves no window.
# without-windows.sh makes sure of it, even if the arguments were accepted. `make build` builds it first.
# It also compares INSTALL.md with the program, and looks whether the instructions name what the package installs.
# Usage: check-gather-options.sh [FOLDER-WITH-THE-PROGRAM]
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
program="${1:-$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)}/gather-windows"
home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
# macOS gives this folder to a program instead of the real home folder.
export CFFIXED_USER_HOME="$home"

refuses() {
    local bad="$1" status=0 output errors
    shift
    output="$(Scripts/without-windows.sh "$program" "$@" 2>/dev/null)" || status=$?
    errors="$(Scripts/without-windows.sh "$program" "$@" 2>&1 >/dev/null)" || true
    if [[ $status -ne 2 || -n "$output" || "$errors" != "Unknown option $bad. Run \"gather-windows --help\". ERR: 1019" ]]; then
        echo "FAILED: gather-windows $*: status $status, output: $output$errors" >&2
        exit 1
    fi
}

refuses --no-such-option --no-such-option
refuses --no-such-option --all --force --no-such-option
refuses stray --dry-run stray
refuses stray --version stray

for options in --version "--all --version"; do
    status=0
    read -r -a arguments <<< "$options"
    output="$(Scripts/without-windows.sh "$program" "${arguments[@]}" 2>&1)" || status=$?
    if [[ $status -ne 0 || ! "$output" =~ ^gather-windows\ [0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "FAILED: gather-windows $options: status $status, output: $output" >&2
        exit 1
    fi
done
for options in --help -h "--all --help" "--help --no-such-option"; do
    status=0
    read -r -a arguments <<< "$options"
    output="$(Scripts/without-windows.sh "$program" "${arguments[@]}" 2>/dev/null)" || status=$?
    errors="$(Scripts/without-windows.sh "$program" "${arguments[@]}" 2>&1 >/dev/null)" || true
    if [[ $status -ne 0 || -n "$errors" || "$output" != "Usage: gather-windows "*"  --help "* ]]; then
        echo "FAILED: gather-windows $options: status $status, output: $output$errors" >&2
        exit 1
    fi
done
# A run that could move a window would leave a log.
[[ -z "$(ls -A "$home")" ]] || { echo "FAILED: gather-windows --help or --version created a file" >&2; exit 1; }

# The program names the first option that it does not know. So it knows all of those before --no-such-option.
commands="$(sed -nE 's/^ *(gather-windows( .*)?)$/\1/p' INSTALL.md)"
[[ "$commands" == *"gather-windows --dry-run"* ]] || { echo "FAILED: INSTALL.md has no commands" >&2; exit 1; }
while read -r -a words; do refuses --no-such-option "${words[@]:1}" --no-such-option; done <<< "$commands"
# Also in the text.
while read -r option; do refuses --no-such-option "$option" --no-such-option; done < <(grep -vE '(^ *|`)(spctl|shasum|sudo|codesign) ' INSTALL.md | grep -oE -e '--[a-z][a-z-]*' | sort -u)
# check.yml deletes the same two on a Mac that is thrown away, and installs again.
both=$'/usr/local/bin/gather-windows\n/usr/local/share/doc/gather-windows'
[[ "$(sed -n '/^## Uninstalling$/,/^## Privacy$/s/^- `\(.*\)`$/\1/p' INSTALL.md)" == "$both" &&
    "$(sed -n '/^UNINSTALLING$/,/^MORE INFORMATION$/s/^    //p' Installer/Instructions.txt)" == "$both" ]] ||
    { echo "FAILED: the instructions do not name exactly what the package installs" >&2; exit 1; }

echo "Bad options are refused by gather-windows, --help and --version only print, and INSTALL.md has the right commands"
