#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# == 0 ]]; then
    source Tools/build-output.sh
    begin_build
    "$PWD/build.sh" "$stage/output/Subtitle Reader.app" >/dev/null
    publish_build
    printf '%s\n' "$output/Subtitle Reader.app"
    exit 0
fi
app="${1:?Expected an app destination}"
cache="$(mktemp -d)"
trap 'rm -rf "$cache"' EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Licenses"
cp LICENSE "$app/Contents/Resources/Licenses/Subtitle-Reader-MIT.txt"
ditto Licenses "$app/Contents/Resources/Licenses"
ditto Voice/VoiceSamples "$app/Contents/Resources/VoiceSamples"
cp Voice/silero_worker.py "$app/Contents/Resources/silero_worker.py"
cp Voice/experimental_worker.py "$app/Contents/Resources/experimental_worker.py"
cp Voice/cloning_worker.py Voice/cloning.files "$app/Contents/Resources/"
cp Voice/mlx_worker_bootstrap.py "$app/Contents/Resources/"
cp Voice/terattsv2.files Voice/install_voice_pack.sh Voice/qwen-reference*.wav Voice/qwen-reference*.txt "$app/Contents/Resources/"
cp Voice/voxcpm2-*-ref.wav "$app/Contents/Resources/"
cp Voice/fish-*-ref.wav Voice/fish-reference.txt "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
cp Assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Remove the catalogue from development bundles produced by the earlier local build.
rm -rf "$app/Contents/Resources/GTA VI.srprofile"
arch="$(uname -m)"
xcrun swiftc -parse-as-library -O -target "$arch-apple-macosx15.0" \
    -module-cache-path "$cache" Sources/*.swift -o "$app/Contents/MacOS/SubtitleReader"
xcrun swiftc -O -target "$arch-apple-macosx15.0" -module-cache-path "$cache" Voice/MacSpeechWorker.swift -o "$app/Contents/MacOS/MacSpeechWorker"
xcrun swiftc -parse-as-library -O -target "$arch-apple-macosx15.0" -module-cache-path "$cache" Sources/OCRWire.swift OCR/ReaderOCR.swift -o "$app/Contents/MacOS/ReaderOCR"
codesign --force --sign - "$app/Contents/MacOS/ReaderOCR"
codesign --force --sign - "$app/Contents/MacOS/MacSpeechWorker"
codesign --force --sign - "$app"
printf '%s\n' "$app"
