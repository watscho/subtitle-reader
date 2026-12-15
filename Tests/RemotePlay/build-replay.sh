#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
target=${1:?Supply an empty scratch directory for the two executables.}
tag=${2:-v1.3.0}
case "$tag" in
    v1.3.0|v1.4.0) ;;
    *) echo "Supported controls: v1.3.0, v1.4.0" >&2; exit 2 ;;
esac
mkdir -p "$target/release" "$target/modules"
git archive "$tag" Sources | tar -xf - -C "$target/release"
if [[ "$tag" == v1.3.0 ]]; then
# Expose the release's private method and add timing/original-crop arguments for the bench only.
python3 - "$target/release/Sources/SubtitleCapture.swift" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace('    private func recognize(in', '''    func resetHistory() { orientation = SubtitleOrientation() }
    var appearancePixels: CVPixelBuffer?
    var visionMS = 0.0
    var visionPasses = 0
    private func measure(_ req: VNRecognizeTextRequest, _ handler: VNImageRequestHandler) throws {
        visionPasses += 1
        let t = ProcessInfo.processInfo.systemUptime
        defer { visionMS += (ProcessInfo.processInfo.systemUptime - t) * 1000 }
        try handler.perform([req])
    }
    func recognize(in''').replace('let mirrored = orientation.mirrored', 'visionMS = 0; visionPasses = 0\n        let mirrored = orientation.mirrored')
s = s.replace('try handler.perform([request])', 'try measure(request, handler)').replace('try? handler.perform([retryRequest])', 'try? measure(retryRequest, handler)')
p.write_text(s.replace('subtitle(from: results, in: pixels', 'subtitle(from: results, in: appearancePixels ?? pixels'))
PY
fi
sources=(AppLanguage SubtitleCapture SubtitleGate SubtitleTextSelector SubtitleOrientation SubtitleLine CharacterDialogue CharacterNameDictionary WindowRegion)
old=() new=()
for source in "${sources[@]}"; do
    old+=("$target/release/Sources/$source.swift")
    new+=("Sources/$source.swift")
done
if [[ "$tag" == v1.4.0 ]]; then
    swiftc -D RELEASE_140 -O -module-cache-path "$target/modules" "${old[@]}" "$target/release/Sources/RemotePlayFrames.swift" Tests/RemotePlay/Replay.swift -o "$target/v140"
else
    swiftc -D RELEASE_BASELINE -O -module-cache-path "$target/modules" "${old[@]}" Tests/RemotePlay/Replay.swift -o "$target/baseline"
fi
swiftc -parse-as-library -O Sources/OCRWire.swift OCR/ReaderOCR.swift -o "$target/ReaderOCR"
swiftc -O -module-cache-path "$target/modules" Sources/OCRWire.swift Sources/OCRWorker.swift "${new[@]}" Sources/RemotePlayFrames.swift Tests/RemotePlay/Replay.swift -o "$target/candidate"
