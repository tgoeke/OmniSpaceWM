#!/bin/bash
# Whether a program is the released gather-windows, signed with a Developer ID. Status 3 is a clear no, and any other one
# except 0 means that it is not known.
# Usage: is-released.sh PROGRAM
exec codesign --verify -R='identifier "works.summitcode.omnispacewm.gather-windows" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13]' "$1"
