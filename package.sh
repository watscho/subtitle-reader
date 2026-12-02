#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
project="$(pwd -P)"
output="$project/build"
mkdir -p "$output"
stage="$(mktemp -d "$output/.package.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
volume="$stage/volume"
app="$volume/Subtitle Reader.app"
ditto "$project/Licenses" "$app/Contents/Resources/Licenses"
"$project/build.sh" "$app"
codesign --verify --strict "$app"
ln -s /Applications "$volume/Applications"

image="$output/Subtitle Reader.dmg"
hdiutil create -volname "Subtitle Reader" -srcfolder "$volume" -format UDZO "$stage/Subtitle Reader.dmg"
hdiutil verify "$stage/Subtitle Reader.dmg"
mv -f "$stage/Subtitle Reader.dmg" "$image"
printf '%s\n' "$image"
