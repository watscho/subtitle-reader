# Release handoff for 1.7.6 (127)

Prepared on December 25, 2026. **Nothing has been published yet:** there is no `v1.7.6` tag, no GitHub release and no release DMG. The latest published version is still 1.7.5 (126).

The release is to be built and published from another Mac. Tracked files disappeared from the working folder of the first Mac on December 15, most likely quarantined by its antivirus. Do not take a DMG from that Mac.

| Prepared | State |
| --- | --- |
| App and tests | In `main`. The app sources are those of `187b2aa`. The commit with this file adds only the version and documentation. |
| Version | `Info.plist` says 1.7.6 (127) |
| Release text | [release-notes.md](release-notes.md), with `@SHA@` in place of the checksum |
| Links, dates and the changelog heading | [publication.patch](publication.patch), applied in step 3 so that `main` has no links to a release that does not exist |

## What the release contains

The changes since 1.7.5 are under `Unreleased` in the [changelog](../../../CHANGELOG.md): speech starts sooner after a subtitle, two recognition fixes, playback that survives a change of audio output, longer TeraTTSv2 retention and speaker matching in every Game mode profile. [Measurements and limits](../../research/subtitle-to-sound-dec25.md)

## Checks already passed

On the first Mac, December 25, with the sources of `187b2aa`:

- All 29 Swift suites, the OCR startup and recovery checks and 12 integration programs, including the English and Russian library, roster, voice pack and window selection tests.
- 30 Python tests and the Node download suite.
- Real Silero playback, and 124 captions from a live test window to their voice: all played once in the right voice.

`VoiceScenePlayback` and the live `RegionPreview` check were not run. They need the scene setup and Screen Recording access. [Commands](../../README.md#build-and-test)

Not checked: live PS Remote Play, a two-hour session, and a real change of headphones or speakers (only simulated). The release text says that live Remote Play has not been timed.

## Requirements on the other computer

- A Mac with Apple silicon and Xcode or its Command Line Tools. The app cannot be built on Windows. The checks here used Swift 6.4.2 on macOS 27.2.1.
- Git access to `watscho/subtitle-reader` over SSH, and `gh auth login` with the `watscho` account.
- `rg` and Python 3 for the test script. Node is only needed for the download suite.

## Steps

Run everything from the project root and stop at the first unexpected result.

1. Get the source. The first command must show no local changes and the last must print nothing.

   ```sh
   git status --short --branch
   git switch main && git pull --ff-only
   git ls-files --deleted
   ```

2. Run the tests. This needs an unlocked desktop and opens test windows.

   ```sh
   bash Tests/Integration/check-dialogue-library.sh
   python3 -m unittest discover -s Tests -p '*Tests.py'
   python3 -m unittest discover -s Tests/RemotePlay -p 'test_*.py'
   node Tests/BatchDownloadTests.mjs
   ```

3. Turn on the 1.7.6 links and dates. The patch uses December 25, 2026. If the release goes out on another day, correct the date in `CHANGELOG.md`, `docs/README.md` and `docs/core-quality-plan.md`.

   ```sh
   git apply docs/releases/1.7.6/publication.patch
   ```

4. Build and verify. The version must be 1.7.6 and the build 127.

   ```sh
   ./package.sh
   codesign --verify --deep --strict "build/Subtitle Reader.app"
   plutil -extract CFBundleShortVersionString raw -o - "build/Subtitle Reader.app/Contents/Info.plist"
   plutil -extract CFBundleVersion raw -o - "build/Subtitle Reader.app/Contents/Info.plist"
   cp "build/Subtitle Reader.dmg" build/Subtitle-Reader.dmg
   shasum -a 256 build/Subtitle-Reader.dmg
   ```

   Open the app from the DMG once and read a few subtitles. If PS Remote Play is at hand, check it here.

5. Record the result in [progress.md](../../progress.md): the published release row, the local installer row, the current priority and a `Release 1.7.6 (127)` entry with the SHA-256 from step 4. Then commit and tag. The build in step 4 does not depend on these edits.

   ```sh
   git add CHANGELOG.md README.md docs
   git commit -m "Release Subtitle Reader 1.7.6 with a faster start of speech"
   git tag -a v1.7.6 -m "Subtitle Reader 1.7.6"
   git push origin main v1.7.6
   ```

6. Publish with the checksum filled in.

   ```sh
   sha="$(shasum -a 256 build/Subtitle-Reader.dmg | cut -d' ' -f1)"
   sed "s/@SHA@/$sha/" docs/releases/1.7.6/release-notes.md > build/release-notes.md
   gh release create v1.7.6 build/Subtitle-Reader.dmg --verify-tag --latest --title "Subtitle Reader 1.7.6" --notes-file build/release-notes.md
   ```

7. Check the published file. Both checksums must match, and `releases/latest` must open 1.7.6.

   ```sh
   gh release view v1.7.6 --json assets,isDraft,isPrerelease --jq '.isDraft, .isPrerelease, .assets[].digest'
   shasum -a 256 build/Subtitle-Reader.dmg
   ```

After publication, remove `docs/releases/1.7.6/` and its link in the project status in a follow-up commit.
