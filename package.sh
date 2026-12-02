#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
project="$(pwd -P)"
output="$project/build"
profile="$project/.release-assets/GTA VI.srprofile"
for entry in profile.json dialogue.sqlite speaker-metadata.json en-US.tsv ru-RU.tsv; do
    if [[ ! -f "$profile/$entry" || -L "$profile/$entry" || ! -s "$profile/$entry" ]]; then
        printf 'Missing release profile file %s. Build the catalogue with Tools/prepare-gta-profile.sh first.\n' "$profile/$entry" >&2
        exit 2
    fi
done
verified="$(/usr/bin/sqlite3 -readonly "$profile/dialogue.sqlite" <<'SQL'
    SELECT NOT EXISTS(SELECT 1 FROM events)
       AND NOT EXISTS(SELECT 1 FROM manual)
       AND NOT EXISTS(SELECT 1 FROM source_manual)
       AND NOT EXISTS(SELECT 1 FROM pending_roster)
       AND NOT EXISTS(SELECT 1 FROM character_redirects)
       AND EXISTS(SELECT 1 FROM source_rows WHERE source='gta6-text-lang' AND language='en')
       AND EXISTS(SELECT 1 FROM source_rows WHERE source='gta6-text-lang' AND language='ru')
       AND EXISTS(SELECT 1 FROM source_rows WHERE source='Subtitle Reader · GTA VI Explorer' AND speaker IS NOT NULL)
       AND EXISTS(SELECT 1 FROM source_rows WHERE source='Subtitle Reader · Verified GTA VI' AND speaker IS NOT NULL);
SQL
)"
if [[ "$verified" != "1" ]]; then
    printf 'Expected a GTA VI catalogue with two languages and empty personal tables.\n' >&2
    exit 2
fi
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
