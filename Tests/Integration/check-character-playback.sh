#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
flags=(-parse-as-library -target "$(uname -m)-apple-macosx15.0" -module-cache-path "$scratch/modules")
swiftc "${flags[@]}" -enable-testing -emit-library -emit-module -module-name ReaderCore \
    -emit-module-path "$scratch/ReaderCore.swiftmodule" Sources/*.swift -o "$scratch/libReaderCore.dylib"
swiftc "${flags[@]}" -I "$scratch" -L "$scratch" -lReaderCore -Xlinker -rpath -Xlinker "$scratch" \
    Tests/Integration/CharacterPlayback.swift -o "$scratch/check"
"$scratch/check"
