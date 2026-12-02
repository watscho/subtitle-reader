#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-$PWD/build/Subtitle Reader.app}"
cache="$(mktemp -d)"
trap 'rm -rf "$cache"' EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Licenses"
cp LICENSE "$app/Contents/Resources/Licenses/Subtitle-Reader-MIT.txt"
cp Licenses/Faker.txt "$app/Contents/Resources/Licenses/"
cp Voice/silero_worker.py "$app/Contents/Resources/silero_worker.py"
cp Voice/experimental_worker.py "$app/Contents/Resources/experimental_worker.py"
cp Voice/install_voice_pack.sh Voice/qwen-reference*.wav Voice/qwen-reference*.txt "$app/Contents/Resources/"
cp Voice/voxcpm2-*-ref.wav "$app/Contents/Resources/"
cp Voice/fish-*-ref.wav Voice/fish-reference.txt "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
cp Assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
profile="$PWD/.release-assets/GTA VI.srprofile"
if [[ -d "$profile" ]]; then
    bundled="$app/Contents/Resources/GTA VI.srprofile"
    mkdir -p "$bundled"
    for entry in profile.json dialogue.sqlite speaker-metadata.json en-US.tsv ru-RU.tsv; do
        cp "$profile/$entry" "$bundled/"
    done
fi
arch="$(uname -m)"
xcrun swiftc -parse-as-library -O -target "$arch-apple-macosx15.0" \
    -module-cache-path "$cache" Sources/*.swift -o "$app/Contents/MacOS/SubtitleReader"
codesign --force --sign - "$app"
printf '%s\n' "$app"
