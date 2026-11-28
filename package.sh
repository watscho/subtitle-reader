#!/bin/bash
set -euo pipefail

if [[ $# != 1 || ! -x "$1/bin/python" ]]; then
    echo "Usage: $0 /absolute/path/to/standalone-python" >&2
    exit 1
fi
standalone_python="$(cd "$1" && pwd -P)"
cd "$(dirname "$0")"
project="$PWD"
development_python="$project/.silero/venv/bin/python"
model="$project/.silero/v5_6_ru.pt"
if [[ ! -x "$development_python" || ! -f "$model" ]]; then
    echo "The local Silero runtime and model are required to package the installer." >&2
    exit 1
fi

version="$("$development_python" -c 'import platform; print(platform.python_version())')"
site_packages="$("$development_python" -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"
if [[ "$("$standalone_python/bin/python" -c 'import platform; print(platform.python_version())')" != "$version" ]]; then
    echo "The standalone Python must match the Silero Python version ($version)." >&2
    exit 1
fi

stage="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$stage"' EXIT
volume="$stage/volume"
app="$volume/Subtitle Reader.app"
silero="$app/Contents/Resources/Silero"
mkdir -p "$silero"
ditto "$standalone_python" "$silero/venv"
bundled_site="$("$silero/venv/bin/python" -I -B -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"
if [[ "$bundled_site" != "$silero/venv/"* ]]; then
    echo "This Python distribution does not use a relocatable site-packages directory." >&2
    exit 1
fi
ditto "$site_packages" "$bundled_site"
cp "$model" "$silero/v5_6_ru.pt"
ditto "$project/Licenses" "$app/Contents/Resources/Licenses"
"$project/build.sh" "$app"
codesign --verify --strict "$app"
ln -s /Applications "$volume/Applications"

image="$project/build/Subtitle Reader.dmg"
hdiutil create -volname "Subtitle Reader" -srcfolder "$volume" -format UDZO "$stage/Subtitle Reader.dmg"
hdiutil verify "$stage/Subtitle Reader.dmg"
mv -f "$stage/Subtitle Reader.dmg" "$image"
printf '%s\n' "$image"
