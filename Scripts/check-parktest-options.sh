#!/bin/bash
# Starts parktest with bad arguments and --help only, so it creates no display and moves no window.
# without-windows.sh makes sure of it, even if the arguments were accepted. `make build` builds it first.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
program="$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)/parktest"

refuses() {
    local expected="$1" status=0 output errors
    shift
    output="$(Scripts/without-windows.sh "$program" "$@" 2>/dev/null)" || status=$?
    errors="$(Scripts/without-windows.sh "$program" "$@" 2>&1 >/dev/null)" || true
    if [[ $status -ne 2 || -n "$output" || "$errors" != "$expected Run \"parktest --help\". ERR: 1019" ]]; then
        echo "FAILED: parktest $*: status $status, output: $output$errors" >&2
        exit 1
    fi
}

refuses "The command is missing."
refuses "Unknown command --no-such-option." --no-such-option
refuses "Unknown command own." own
refuses "Unknown option --no-such-option." plan --no-such-option
refuses "plan does not accept --put-back." plan --put-back
refuses "Unknown option --no-such-option." test-windows --put-back --no-such-option
refuses "fights-back does not accept --apps." fights-back --apps Notes
refuses "Unknown option --no-such-option." fights-back --put-back --no-such-option
refuses "Unknown option --no-such-option." reopens --no-such-option
refuses "--hold needs a whole number from 1 to 60." test-windows --hold
refuses "--hold needs a whole number from 1 to 60." apps --apps Notes --hold 61
refuses "--hold was given twice." test-windows --hold 5 --hold 5
refuses "reopens does not accept --hold." reopens --hold 10
refuses "restore does not accept --put-back." restore --put-back
refuses "settings does not accept --hold." settings --hold 10
refuses "log does not accept --put-back." log --put-back
refuses "apps needs --all or --apps." apps
refuses "--apps needs names, such as \"Notes,Finder\"." apps --put-back --apps ""
refuses "Use --all or --apps, not both." apps --apps Notes --all
refuses "test-windows does not accept --all." test-windows --all

home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
# macOS gives this folder to a program instead of the real home folder.
export CFFIXED_USER_HOME="$home"
for options in --help -h "test-windows --help" "apps --all -h" "restore --help" "log --help" "own --help"; do
    status=0
    read -r -a arguments <<< "$options"
    output="$(Scripts/without-windows.sh "$program" "${arguments[@]}" 2>/dev/null)" || status=$?
    errors="$(Scripts/without-windows.sh "$program" "${arguments[@]}" 2>&1 >/dev/null)" || true
    if [[ $status -ne 0 || -n "$errors" || "$output" != "Usage: parktest plan"*"  --help "* ]]; then
        echo "FAILED: parktest $options: status $status, output: $output$errors" >&2
        exit 1
    fi
done
[[ -z "$(ls -A "$home")" ]] || { echo "FAILED: parktest --help created a file" >&2; exit 1; }

echo "Bad arguments are refused by parktest, and --help only prints the usage"
