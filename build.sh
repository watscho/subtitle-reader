#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-$PWD/build/Subtitle Reader.app}"
cache="$(mktemp -d)"
trap 'rm -rf "$cache"' EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Licenses"
cp LICENSE "$app/Contents/Resources/Licenses/Subtitle-Reader-MIT.txt"
cp Voice/silero_worker.py "$app/Contents/Resources/silero_worker.py"
cp Info.plist "$app/Contents/Info.plist"
cp Assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
arch="$(uname -m)"
xcrun swiftc -parse-as-library -O -target "$arch-apple-macosx15.0" \
    -module-cache-path "$cache" Sources/*.swift -o "$app/Contents/MacOS/SubtitleReader"
codesign --force --sign - "$app"
printf '%s\n' "$app"
