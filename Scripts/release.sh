#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project"

./Scripts/build-app.sh >/dev/null
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
archive="dist/MacMonitor-$version.zip"

mkdir -p dist
rm -f "$archive"
ditto -c -k --keepParent "MacMonitor.app" "$archive"

printf 'Sürüm:  v%s\nPaket:  %s\nSHA256: %s\n' \
    "$version" "$project/$archive" "$(shasum -a 256 "$archive" | cut -d ' ' -f 1)"
