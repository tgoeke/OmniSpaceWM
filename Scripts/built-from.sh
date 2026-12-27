#!/bin/bash
# Prints the version and the commit that are built into gather-windows, such as "0.1.0 (commit 0123456ab)", without
# starting it. The program itself writes them only into its logs.
# Usage: built-from.sh PROGRAM
set -euo pipefail
text="$(strings -a "$1" | sed -nE 's/^([0-9]+\.[0-9]+\.[0-9]+ \(commit [^)]+\))$/\1/p')"
[[ -n "$text" && "$text" != *$'\n'* ]] || { echo "FAILED: $1 does not name one commit: $text" >&2; exit 1; }
echo "$text"
