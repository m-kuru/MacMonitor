#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project"

swift build -c release --product SystemMonitor
products="$(swift build -c release --show-bin-path)"
bundle="$project/Sistem Monitörü.app"

mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$products/SystemMonitor" "$bundle/Contents/MacOS/SystemMonitor"
install -m 644 Resources/Info.plist "$bundle/Contents/Info.plist"
install -m 644 Resources/AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
printf '%s\n' "$bundle"
