#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
project="$PWD"
stage="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$stage"' EXIT
volume="$stage/volume"
app="$volume/Subtitle Reader.app"
ditto "$project/Licenses" "$app/Contents/Resources/Licenses"
"$project/build.sh" "$app"
codesign --verify --strict "$app"
ln -s /Applications "$volume/Applications"

mkdir -p "$project/build"
image="$project/build/Subtitle Reader.dmg"
hdiutil create -volname "Subtitle Reader" -srcfolder "$volume" -format UDZO "$stage/Subtitle Reader.dmg"
hdiutil verify "$stage/Subtitle Reader.dmg"
mv -f "$stage/Subtitle Reader.dmg" "$image"
printf '%s\n' "$image"
