#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
exec /bin/bash "$PWD/Voice/install_voice_pack.sh" "${1:-}" \
    "$HOME/Library/Application Support/Subtitle Reader/Voice Models"
