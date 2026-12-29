#!/bin/bash
# Tries how window-positions.swift prints positions that no display can have. An application can report any number.
# It asks no application, and opens nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
folder="$(mktemp -d)"
trap 'rm -rf "${folder:?}"' EXIT

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

{
    echo "import CoreGraphics"
    sed -n -e '/^func usable(/,/^}/p' -e '/^func text(/,/^}/p' Scripts/window-positions.swift
    cat <<'SWIFT'
for x in [CGFloat.nan, .infinity, -.infinity, 1e30, -1e30, 1e18, -1190.4] {
    print(text(usable(CGRect(x: x, y: 0, width: 400, height: 300))))
    print(text(usable(CGRect(x: 0, y: 0, width: 400, height: x))))
}
SWIFT
} > "$folder/main.swift"
xcrun swiftc -swift-version 6 "$folder/main.swift" -o "$folder/positions"
said="$("$folder/positions" 2>&1)" || fail "a position ends the program: $said"
[[ "$(head -n 12 <<< "$said" | sort -u)" == "not given" ]] || fail "it uses a position that no display can have: $said"
# The last one has a negative height.
[[ "$(tail -n 1 <<< "$said")" == "not given" ]] || fail "it uses a negative size: $said"
[[ "$(tail -n 2 <<< "$said" | head -n 1)" == "(-1190, 0), 400 x 300" ]] || fail "it does not print a usual position: $said"
echo "A position that no display can have does not end window-positions"
