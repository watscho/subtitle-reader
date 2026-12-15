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
rmdir "$dir/first-call"
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
if mkdir first-call 2>/dev/null; then
    exec ./OCRRecoveryTests --stall-after-read
fi
exec ./real-ocr
WORKER
"$dir/OCRRecoveryTests" --blocked-preparation
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
exec ./OCRRecoveryTests --slow-start-worker
WORKER
"$dir/OCRRecoveryTests" --slow-start
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
if mkdir suspended 2>/dev/null; then
    exec ./OCRRecoveryTests --slow-start-worker --suspend
fi
exec ./real-ocr
WORKER
"$dir/OCRRecoveryTests" --blocked-preparation
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
exec ./OCRRecoveryTests --burst-worker
WORKER
"$dir/OCRRecoveryTests" --burst
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
if mkdir stopped-1 2>/dev/null || mkdir stopped-2 2>/dev/null; then
    exec ./OCRRecoveryTests --slow-start-worker --suspend
fi
exec ./OCRRecoveryTests --burst-worker
WORKER
"$dir/OCRRecoveryTests" --burst --interrupt
cat > "$dir/ReaderOCR" <<'WORKER'
#!/bin/bash
cd "$(dirname "$0")"
exec ./OCRRecoveryTests --vision-error-worker
WORKER
"$dir/OCRRecoveryTests" --vision-errors
