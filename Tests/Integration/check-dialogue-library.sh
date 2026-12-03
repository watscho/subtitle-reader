#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
flags=(-parse-as-library -target "$(uname -m)-apple-macosx15.0" -module-cache-path "$scratch/modules")
swiftc "${flags[@]}" -enable-testing -emit-library -emit-module -module-name ReaderCore \
    -emit-module-path "$scratch/ReaderCore.swiftmodule" Sources/*.swift -o "$scratch/libReaderCore.dylib"
swiftc -O -module-cache-path "$scratch/modules" Voice/MacSpeechWorker.swift -o "$scratch/MacSpeechWorker"
for source in Tests/*Tests.swift Tests/Integration/*.swift; do
    name="$(basename "$source" .swift)"
    test="$scratch/$name.swift"
    if rg -q '^@testable import ReaderCore' "$source"; then
        cp "$source" "$test"
    else
        { echo '@testable import ReaderCore'; cat "$source"; } > "$test"
    fi
    swiftc "${flags[@]}" -I "$scratch" -L "$scratch" -lReaderCore -Xlinker -rpath -Xlinker "$scratch" \
        "$test" -o "$scratch/$name"
    "$scratch/$name"
done
