#!/bin/bash
# Run after building OCRRecoveryTests, ReaderOCR and ReaderCore in $1.
set -euo pipefail
src="${1:?Missing test directory}"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
cp "$src/OCRRecoveryTests" "$dir/"
cp "$src/ReaderOCR" "$dir/real-ocr"
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
if mkdir first-call 2>/dev/null; then
    kill -STOP "$$"
fi
exec ./real-ocr
WORKER
chmod +x "$dir/ReaderOCR"
"$dir/OCRRecoveryTests" --blocked-preparation --cancel
rmdir "$dir/first-call"
"$dir/OCRRecoveryTests" --blocked-preparation
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
exec ./OCRRecoveryTests --vision-error-worker
WORKER
"$dir/OCRRecoveryTests" --vision-errors
