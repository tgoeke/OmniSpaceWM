#!/bin/bash
# Checks one package that `make package` made, without installing it. Build the tools first, with `make build`.
# Usage: check-package-contents.sh PACKAGE "0.1.0 (commit 0123456ab)" [--not-started]
#        --not-started leaves out everything that starts the program, for a Mac with an older macOS than it needs.
set -euo pipefail
package="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
source="$2"
starts="${3:-yes}"
version="${source%% *}"
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
guard="$PWD/Scripts/without-windows.sh"
id=works.summitcode.omnispacewm.gather-windows

fail() {
    echo "FAILED: $1" >&2
    exit 1
}

[[ $# -le 3 && ( "$starts" == yes || "$starts" == --not-started ) ]] || fail "unknown option: ${*:3}"

content="$folder/content"
pkgutil --expand "$package" "$folder/parts"
pkgutil --expand-full "$package" "$content"
info="$content/gather-windows.pkg/PackageInfo"
attribute() { xmllint --xpath "string($1)" "$2"; }

echo "- Only the program, the license and the instructions, all of them of root, and no install script"
cat > "$folder/expected" <<'FILES'
drwxr-xr-x 0 0 .
drwxr-xr-x 0 0 ./usr
drwxr-xr-x 0 0 ./usr/local
drwxr-xr-x 0 0 ./usr/local/bin
-rwxr-xr-x 0 0 ./usr/local/bin/gather-windows
drwxr-xr-x 0 0 ./usr/local/share
drwxr-xr-x 0 0 ./usr/local/share/doc
drwxr-xr-x 0 0 ./usr/local/share/doc/gather-windows
-rw-r--r-- 0 0 ./usr/local/share/doc/gather-windows/Instructions.txt
-rw-r--r-- 0 0 ./usr/local/share/doc/gather-windows/LICENSE
FILES
parts="$folder/parts/gather-windows.pkg"
# The list and the files are written separately. pipefail makes sure that each command worked.
lsbom -p Mugf "$parts/Bom" | awk '{ print $1, $2, $3, $4 }' > "$folder/list" || fail "the list cannot be read"
gunzip -c "$parts/Payload" | cpio -itvn --quiet | awk '{ print $1, $3, $4, $NF }' > "$folder/payload" ||
    fail "the files cannot be read"
diff "$folder/expected" "$folder/list" || fail "the list of the package is not as expected"
diff "$folder/expected" "$folder/payload" || fail "the files of the package are not as expected"
[[ "$(cd "$content" && find . -type f ! -path './gather-windows.pkg/Payload/*' | LC_ALL=C sort | tr '\n' ' ')" == \
    "./Distribution ./Resources/Instructions.txt ./gather-windows.pkg/Bom ./gather-windows.pkg/PackageInfo " ]] || fail "the package has other parts"
[[ "$(xmllint --xpath 'count(//scripts)' "$info")" == 0 ]] || fail "the package runs a script"
documents="$content/gather-windows.pkg/Payload/usr/local/share/doc/gather-windows"
cmp LICENSE "$documents/LICENSE" || fail "another license"
cmp Installer/Instructions.txt "$documents/Instructions.txt" || fail "other instructions"

table="$(xar --dump-toc=- -f "$package")" || fail "the table of the package cannot be read"
[[ "$table" == *"<name>Payload</name>"* && "$table" != *"<user>"* && "$table" != *"<uid>"* ]] || fail "it names the account that built it"

echo "- A fixed place, and folders that exist stay as they are"
[[ "$(attribute '//pkg-info/@overwrite-permissions' "$info")" == false ]] || fail "it could change folders that exist"
[[ "$(attribute '//pkg-info/@identifier' "$info")" == "$id" ]] || fail "another identifier"
[[ "$(attribute '//pkg-info/@version' "$info")" == "$version" ]] || fail "another version of the package"
[[ "$(attribute '//pkg-info/@install-location' "$info")" == / ]] || fail "another place"
[[ "$(attribute '//pkg-info/@relocatable' "$info")" != true && "$(xmllint --xpath 'count(//relocate/*)' "$info")" == 0 ]] ||
    fail "macOS could install it somewhere else"

echo "- The version and the commit"
program="$content/gather-windows.pkg/Payload/usr/local/bin/gather-windows"
output="$(Scripts/built-from.sh "$program")" || fail "the commit of the program"
[[ "$output" == "$source" ]] || fail "it was built from: $output, and not: $source"
if [[ "$starts" == yes ]]; then
    output="$("$guard" "$program" --version 2>&1)" || fail "--version: status $?"
    [[ "$output" == "gather-windows $version" ]] || fail "--version printed: $output, and not: gather-windows $version"
    # A run that could move windows writes a log. Without any contact with other programs it moves none, and this folder
    # stands in for the home folder.
    home="$folder/home"
    mkdir "$home"
    output="$(CFFIXED_USER_HOME="$home" "$guard" "$program" 2>&1)" && fail "it ran without the permission: $output"
    [[ "$output" == *" ERR: 1001" ]] || fail "it was not stopped by the missing permission: $output"
    logs=("$home/Library/Logs/omnispacewm/ospark/"*)
    [[ ${#logs[@]} == 1 && "$(head -n 1 "${logs[0]}")" == "ospark log 5e0c8a41: gather-windows, $source, process "* ]] ||
        fail "the first line of the log does not name the version and the commit: $(head -n 1 "${logs[0]}")"
fi
[[ "$(lipo -archs "$program")" == arm64 ]] || fail "the program is for $(lipo -archs "$program")"
codesign --verify --strict "$program" || fail "macOS would not start the program"
[[ "$(codesign -dv "$program" 2>&1)" == *"Identifier=$id"*"(adhoc,runtime)"* ]] ||
    fail "the program has another identifier, or not the limits of a signed release"
requirement='identifier "works.summitcode.omnispacewm.gather-windows" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13]'
[[ "$(tail -n 1 Scripts/is-released.sh)" == "exec codesign --verify -R='$requirement' \"\$1\"" ]] ||
    fail "is-released.sh asks for another signature"
# Only a release has the Developer ID, so check-signed-package.sh sees whether that one passes.
for other in "$program" /bin/ls; do
    status=0
    Scripts/is-released.sh "$other" 2> /dev/null || status=$?
    [[ $status == 3 ]] || fail "$other counts as the released program, or it is not known: status $status"
done
# They would tell who built it.
! LC_ALL=C grep -qaF -e "$PWD" -e "$HOME" "$program" || fail "the program contains paths of this Mac"

echo "- Another kind of Mac is refused, by rules that need no script"
rules="$content/Distribution"
# The messages of macOS start with the name of the product. The one for the processor has no reason, so the title has it.
[[ "$(attribute '//title' "$rules")" == "gather-windows for Apple silicon" ]] || fail "the title does not name the processor"
[[ "$(attribute '//readme/@file' "$rules") $(attribute '//readme/@mime-type' "$rules")" == "Instructions.txt text/plain" ]] ||
    fail "Installer does not show the instructions"
cmp Installer/Instructions.txt "$content/Resources/Instructions.txt" || fail "Installer shows other instructions"
[[ "$(attribute '//options/@hostArchitectures' "$rules")" == arm64 ]] || fail "not only for Apple silicon"
[[ "$(attribute '//volume-check/allowed-os-versions/os-version/@min' "$rules")" == 27.3 &&
    "$(xmllint --xpath 'count(//os-version)' "$rules")" == 1 ]] || fail "not only from macOS 27.3"

echo "- The only script in the rules stops before another program is replaced, and starts none"
[[ "$(xmllint --xpath 'concat(count(//script), count(//@script), count(//installation-check), count(//@allow-external-scripts))' "$rules")" == 1110 &&
    "$(attribute '//installation-check/@script' "$rules")" == "nothingIsReplaced()" ]] || fail "the rules have another script"
attribute '//script' "$rules" > "$folder/rule.js"
[[ "$(< "$folder/rule.js")" == "$(attribute '//script' Installer/distribution.xml)" ]] || fail "the script of the rules changed"
# With stand-ins for the two objects of Installer. They have nothing but this, so that any other call fails.
cat >> "$folder/rule.js" <<'STAND_IN'
ObjC.import('Foundation')
var root
var manager = $.NSFileManager.defaultManager
var system = { files: {
    fileExistsAtPath: path => manager.fileExistsAtPath(root + path),
    linkExistsAtPath: path => ObjC.unwrap(manager.destinationOfSymbolicLinkAtPathError(root + path, null)) !== undefined
} }
var my = { result: {} }
function run(arguments) {
    root = arguments[0]
    if (arguments[1] == 'without links') { delete system.files.linkExistsAtPath }
    var answer = nothingIsReplaced()
    return [typeof answer, answer, my.result.type, my.result.title, my.result.message].join('|')
}
STAND_IN
place="$folder/mac/usr/local/bin/gather-windows"
receipt="$folder/mac/var/db/receipts/$id.plist"
instructions="$folder/mac/usr/local/share/doc/gather-windows/Instructions.txt"
mkdir -p "$(dirname "$place")" "$(dirname "$receipt")" "$(dirname "$instructions")"
# Usage: rule stops|"goes on" WHAT ["without links"]
rule() {
    local answer
    answer="$(osascript -l JavaScript "$folder/rule.js" "$folder/mac" "${3:-}")" || fail "the rule fails with $2"
    if [[ "$1" == stops ]]; then
        [[ "$answer" == "boolean|false|Fatal|gather-windows already exists|A file with the name gather-windows already exists in /usr/local/bin. To install this version, move or delete that file, then open this package again." ]]
    else
        [[ "$answer" == "boolean|true|||" ]]
    fi || fail "the rule should be \"$1\" with $2: $answer"
}
rule "goes on" "nothing there"
touch "$place"
rule stops "another program, or ours without a package"
touch "$receipt"
rule stops "another program and a receipt that was left behind"
rm "$receipt"
touch "$instructions"
rule stops "another program and instructions that were left behind"
touch "$receipt"
rule "goes on" "a receipt and instructions, which count as an update whatever the program is"
rm "$receipt" "$instructions" "$place"
mkdir "$place"
rule stops "a folder"
rmdir "$place"
ln -s /bin/ls "$place"
rule stops "a link"
rm "$place"
ln -s /no/such/program "$place"
rule stops "a link without its target"
rule "goes on" "a macOS that cannot look for links" "without links"
touch "$receipt"
rule stops "a link without its target and a receipt that was left behind"
touch "$instructions"
rule "goes on" "a link to a program of ours that was moved"
rm "$place" "$instructions"
rule "goes on" "only an old receipt"

if [[ "$starts" != yes ]]; then
    echo "- Not done here: everything that starts the program"
    exit
fi
echo "- The checks of the built program also pass for the one in the package"
mkdir "$folder/programs"
cp "$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)"/{parktest,ospark-check} "$program" "$folder/programs"
for check in gather-options settings log; do "Scripts/check-$check.sh" "$folder/programs" | sed 's/^/  /'; done
