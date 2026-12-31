#!/bin/bash
# Makes a package from the folder that `pkgutil --expand` gave. Unlike `pkgutil --flatten`, it leaves out the name of the
# account and the times of the files on this Mac, which anyone could read in a published package.
# Usage: flatten-package.sh FOLDER PACKAGE   PACKAGE does not exist yet.
set -euo pipefail
package="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
cd "$1"
xar --distribution --no-compress 'Payload$' -cf "$package" *
