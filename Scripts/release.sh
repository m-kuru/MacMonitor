#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project"

./Scripts/build-app.sh >/dev/null 2>&1
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
image="dist/MacMonitor-$version.dmg"

# The disk image shows the app next to an Applications shortcut to drag it onto.
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
ditto MacMonitor.app "$staging/MacMonitor.app"
ln -s /Applications "$staging/Applications"

mkdir -p dist
rm -f "$image"
# hdiutil still works everywhere; newer macOS only warns that it's deprecated.
hdiutil create -volname "MacMonitor" -srcfolder "$staging" -fs HFS+ -format UDZO -ov "$image" \
    >/dev/null 2> >(grep -v 'is deprecated' >&2)

printf 'Sürüm:  v%s\nPaket:  %s\nSHA256: %s\n' \
    "$version" "$project/$image" "$(shasum -a 256 "$image" | cut -d ' ' -f 1)"
