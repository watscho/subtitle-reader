#!/bin/bash
# Time captions from their first appearance in a window to their voice.
# Usage: check-subtitle-latency.sh <output directory> [ru|en ...]
# A small video window stays in front for about 75 seconds per language. The speakers stay silent.
# SUBTITLE_TEST_LATENCY_CLIP and SUBTITLE_TEST_LATENCY_CUES replace the generated clip with local 1728x972 footage
# and a tab-separated table of its captions: start, end, kind, voice, name, text.
# SUBTITLE_TEST_LATENCY_STANDARD=1 measures capture without the Remote Play option.
set -euo pipefail
output="$(mkdir -p "${1:?Supply an output directory.}" && cd "$1" && pwd)"
shift
cd "$(dirname "$0")/../.."
[[ $# -gt 0 ]] || set -- ru en
bin="$(mktemp -d)"
trap 'rm -rf "$bin"' EXIT
flags=(-O -parse-as-library -target "$(uname -m)-apple-macosx15.0")
swiftc "${flags[@]}" -module-cache-path "$bin/ocr" Sources/OCRWire.swift OCR/ReaderOCR.swift -o "$bin/ReaderOCR" &
helper=$!
swiftc "${flags[@]}" -module-cache-path "$bin/modules" -enable-testing -emit-library -emit-module -module-name ReaderCore \
    -emit-module-path "$bin/ReaderCore.swiftmodule" Sources/*.swift -o "$bin/libReaderCore.dylib"
swiftc "${flags[@]}" -module-cache-path "$bin/modules" -I "$bin" -L "$bin" -lReaderCore -Xlinker -rpath -Xlinker "$bin" \
    Tests/Integration/Live/SubtitleToSound.swift Tests/Integration/Live/CaptionClip.swift -o "$bin/SubtitleToSound"
wait "$helper"
for language in "$@"; do
    SUBTITLE_TEST_LATENCY="$language" SUBTITLE_TEST_LATENCY_OUTPUT="$output" \
        SUBTITLE_TEST_LATENCY_NAME="${SUBTITLE_TEST_LATENCY_NAME:-}${language}" "$bin/SubtitleToSound"
done
