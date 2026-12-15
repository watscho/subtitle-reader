#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
project="$(pwd -P)"
source Tools/build-output.sh
begin_build
volume="$stage/volume"
app="$volume/Subtitle Reader.app"
"$project/build.sh" "$app"
codesign --verify --strict "$app"
ln -s /Applications "$volume/Applications"

image="$stage/output/Subtitle Reader.dmg"
hdiutil create -volname "Subtitle Reader" -srcfolder "$volume" -format UDZO "$image"
hdiutil verify "$image"
mv "$app" "$stage/output/"
publish_build
printf '%s\n' "$output/Subtitle Reader.dmg"
