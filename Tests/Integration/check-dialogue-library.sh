#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
flags=(-parse-as-library -target "$(uname -m)-apple-macosx15.0" -module-cache-path "$scratch/modules")
swiftc "${flags[@]}" -enable-testing -emit-library -emit-module -module-name ReaderCore \
    -emit-module-path "$scratch/ReaderCore.swiftmodule" Sources/*.swift -o "$scratch/libReaderCore.dylib"
swiftc -O -module-cache-path "$scratch/modules" Voice/MacSpeechWorker.swift -o "$scratch/MacSpeechWorker"
swiftc "${flags[@]}" Sources/OCRWire.swift OCR/ReaderOCR.swift -o "$scratch/ReaderOCR"
ditto Voice/VoiceSamples "$scratch/VoiceSamples"
sources=(Tests/*Tests.swift Tests/Integration/*.swift)
if [[ "${SUBTITLE_TEST_LIVE_PREVIEW:-0}" == 1 ]]; then
    sources+=(Tests/Integration/Live/RegionPreview.swift)
fi
for source in "${sources[@]}"; do
    name="$(basename "$source" .swift)"
    test="$scratch/$name.swift"
    if rg -q '^@testable import ReaderCore' "$source"; then
        cp "$source" "$test"
    else
        { echo '@testable import ReaderCore'; cat "$source"; } > "$test"
    fi
    swiftc "${flags[@]}" -I "$scratch" -L "$scratch" -lReaderCore -Xlinker -rpath -Xlinker "$scratch" \
        "$test" -o "$scratch/$name"
    if [[ "$name" == RegionPreview ]]; then
        # Saved window matching needs a bundle ID from ScreenCaptureKit.
        contents="$scratch/RegionPreview.app/Contents"
        mkdir -p "$contents/MacOS"
        cp "$scratch/RegionPreview" "$scratch/ReaderOCR" "$scratch/MacSpeechWorker" "$contents/MacOS/"
        cat > "$contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.reader.RegionPreview</string>
  <key>CFBundleExecutable</key><string>RegionPreview</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
        "$contents/MacOS/RegionPreview"
    else
        "$scratch/$name"
    fi
    if [[ "$name" == OCRRecoveryTests ]]; then bash Tests/Integration/check-ocr-startup.sh "$scratch"; fi
done
