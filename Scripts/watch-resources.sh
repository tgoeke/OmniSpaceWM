#!/bin/bash
# Writes down how much memory and storage a check needs.
# Usage: watch-resources.sh watch FILE    adds a line every WATCH_PAUSE seconds (default: 5), until it is ended
#        watch-resources.sh report FILE   says the most that was used, and the least storage that was free
set -euo pipefail

sample() {
  local used swap free
  used="$(vm_stat | awk '
    /page size of/ { size = $8 }
    /^(Anonymous pages|Pages wired down|Pages occupied by compressor):/ { pages += $NF }
    END { printf "%d", pages * size / 1048576 }')"
  swap="$(sysctl -n vm.swapusage | sed -E 's/.* used = ([0-9]+).*/\1/')"
  free="$(df -m . | awk 'NR == 2 { print $4 }')"
  echo "$used $swap $free"
}

[[ $# == 2 ]] || { echo "Usage: watch-resources.sh watch|report FILE" >&2; exit 64; }
case "$1" in
  watch)
    while :; do
      sample >> "$2"
      sleep "${WATCH_PAUSE:-5}"
    done
    ;;
  report)
    [[ -s "$2" ]] || { echo "Memory and storage were not measured."; exit; }
    echo "$(sysctl -n hw.ncpu) processors, $(($(sysctl -n hw.memsize) / 1073741824)) GB of memory."
    awk '
      NF == 3 { if ($1 > used) used = $1; if ($2 > swap) swap = $2; if (!n++ || $3 < free) free = $3; if (n == 1) first = $3 }
      END { if (!n) { print "Memory and storage could not be read."; exit }
        printf "At most %.1f GB of memory and %.1f GB of swap were used. %.1f GB of storage were free at first, and at least %.1f GB later.\n",
        used / 1024, swap / 1024, first / 1024, free / 1024 }' "$2"
    ;;
  *) echo "Usage: watch-resources.sh watch|report FILE" >&2; exit 64 ;;
esac
