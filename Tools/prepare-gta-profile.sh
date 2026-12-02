#!/bin/bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
    printf 'Usage: bash Tools/prepare-gta-profile.sh ARCHIVE_ZIP PROFILE_DATA_DIRECTORY PREFERENCES_PLIST\n' >&2
    exit 2
fi

archive="$1"
profile_data="$2"
preferences="$3"
cd "$(dirname "$0")/.."
assets="$PWD/.release-assets"
destination="$assets/GTA VI.srprofile"
if [[ -e "$destination" ]]; then
    printf 'A release profile already exists at %s\n' "$destination" >&2
    exit 2
fi

mkdir -p "$assets"
scratch="$(mktemp -d "$assets/.prepare.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
package="$scratch/GTA VI.srprofile"
mkdir "$package"
for locale in en-US ru-RU; do
    unzip -p "$archive" "gta6-text-lang-main/$locale.tsv" > "$package/$locale.tsv"
    test -s "$package/$locale.tsv"
done

flags=(-parse-as-library -O -target "$(uname -m)-apple-macosx15.0" -module-cache-path "$scratch/modules")
xcrun swiftc "${flags[@]}" -enable-testing -emit-library -emit-module -module-name ReaderCore \
    -emit-module-path "$scratch/ReaderCore.swiftmodule" Sources/*.swift -o "$scratch/libReaderCore.dylib"
xcrun swiftc "${flags[@]}" -I "$scratch" -L "$scratch" -lReaderCore -Xlinker -rpath -Xlinker "$scratch" \
    Tools/BuildGTAProfile.swift -o "$scratch/build-profile"
"$scratch/build-profile" "$profile_data" "$preferences" "$package"
rm -f "$package/dialogue.sqlite-shm"
mv "$package" "$destination"
printf '%s\n' "$destination"
