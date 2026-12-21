#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

# Command Line Tools keep the Swift Testing macros in a separate folder.
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -d "$plugins" ]]; then
    swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
else
    swift test "$@"
fi
