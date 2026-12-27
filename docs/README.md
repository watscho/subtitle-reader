# Subtitle Reader documentation

[Subtitle Reader 1.7.9 (135)](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.9) shipped on December 27, 2026 for Apple silicon and macOS 15 or later. [Download the DMG](https://github.com/watscho/subtitle-reader/releases/download/v1.7.9/Subtitle-Reader.dmg) · [Changelog](../CHANGELOG.md) · [Checksum and release checks](progress.md#verification-results)

Start with [project status](progress.md) for verified behavior and open issues. The [quality plan](core-quality-plan.md) lists the next checks for delayed speech, missed lines and memory use.

| Question | Guide |
| --- | --- |
| Which Macs can run the app, and what does voice setup require? | [Minimum system requirements](../README.md#minimum-system-requirements) |
| How do I install the app, choose voices, and start reading subtitles? | [User guide](../README.md) |
| How do I set up game profiles, characters, personal voices, and background speech? | [Game mode](game-mode.md) |
| How do I import bilingual subtitles, preview a voice or manage recordings in bulk? | [Dialogue library](dialogue-library.md) |
| How does bulk dubbing reuse prompts and reduce model tokens? | [Dubbing workflow and token budget](dubbing-workflow.md) |
| How did the OCR methods compare, and why did we keep the current one? | [PS Remote Play OCR evaluation](remote-play-ocr.md) |
| How can I replay gameplay without PS Remote Play? | [82-second replay instructions](research/performance-build112.md#repeat-the-gameplay-check) · [Four source excerpts](research/performance-build113.md#four-russian-gameplay-excerpts) |
| What changed in recognition, speech latency and memory use? | [Performance reports by build](#performance-reports) |
| How fast and accurate are XTTS-v2, F5-TTS Russian and ESpeech? | [Measurements and app integration](research/gta-voices-dec15.md#app-integration-in-build-134) |
| How do the four Russian TeraTTSv2 voices sound? | [GTA dialogue comparison and app integration](research/gta-voices-dec15.md) |
| How did we check L2, duplicate lines, speech queue behavior, and pronunciation? | [NPC dialogue and voice comparisons](npc-dialogue-audio.md) |
| How did earlier scenes perform with different capture regions? | [Gameplay scenes and baseline measurements](research/gta-vi-game-optimization-ru.md) |
| How much memory does each voice use during dense game dialogue? | [Build 71 comparison and playback checks](research/voice-memory-build71.md) · [Build 70 baseline](research/voice-memory-queues.md) |
| What caused the speech memory spikes, and how did 1.5.2 fix them? | [Voice memory and playback fixes](research/voice-memory-postmortem.md) |
| How did earlier window capture tests compare 5 and 8 Hz? | [GTA speech latency](remote-play-audio.md) |
| What changed in each release, and how did the voice models compare on speed? | [Changelog and voice benchmarks](../CHANGELOG.md) |
| What stages and acceptance criteria did we use for OCR and bulk character playback settings? | [Validation plan and results](superpowers/plans/2026-12-02-remote-play-ocr-character-playback.md) |

## Performance reports

Build 113 shipped as 1.7.3. The subsequent development builds through 123 still reported 1.7.3. The final [1.7.4 package checks](progress.md#verification-results) cover build 124. We tested TeraTTSv2 in build 125 and packaged 1.7.5 as build 126. The December 25 measurements describe the source released as 1.7.6 (127). The timing comparisons below identify the actual builds tested.

| Topic | Reports |
| --- | --- |
| Playback speed, stray Latin text and voice warmth | [Builds 131 and 132 on saved sessions, December 25](research/dialogue-pace-dec25.md) |
| From a visible subtitle to its voice | [Live window, real captions and audio output, December 25](research/subtitle-to-sound-dec25.md) |
| Brief subtitles and Vision recovery | [Consecutive slow reads and stalled helpers on 123](research/performance-build123.md) · [Overlapping replies on 122](research/performance-build122.md) · [Single-frame checks on 121](research/performance-build121.md) |
| Speech and memory under load | [Silero pauses on 120](research/performance-build120.md) · [Two-hour test on 119](research/performance-build119.md) · [Preparing the next reply on 118](research/performance-build118.md) |
| Startup and repeated lines | [Preview handoff and memory on 117](research/performance-build117.md) · [First fixes on 114](research/performance-build114.md) · [1.7.3 audit on 113](research/performance-build113.md) |
| Earlier tests | [Extended replay on 112](research/performance-build112.md) · [Large cache on 111](research/performance-build111.md) · [Voice warm-up on 110](research/performance-build110.md) · [Initial audit on 109](research/performance-build109.md) |

## Source code

- **Capture and OCR.** [SubtitleCapture.swift](../Sources/SubtitleCapture.swift) processes captured frames. [OCRWorker.swift](../Sources/OCRWorker.swift) manages startup, deadlines and communication with the helper. The bundled [OCR helper](../OCR/ReaderOCR.swift) runs Apple Vision. [Recovery after a stalled request](remote-play-ocr.md#recovery-after-a-stalled-request) covers deadlines and the live regression test. [CaptionSampler.swift](../Sources/CaptionSampler.swift) chooses the frames to read. [RemotePlayFrames.swift](../Sources/RemotePlayFrames.swift) handles Remote Play frames. [SubtitleGate.swift](../Sources/SubtitleGate.swift) decides when to confirm a subtitle.
- **Profiles and characters.** [GameProfiles.swift](../Sources/GameProfiles.swift) stores game settings. [CharacterLibrary.swift](../Sources/CharacterLibrary.swift) manages names, aliases, and assignments. [CharacterSettingsView.swift](../Sources/CharacterSettingsView.swift) displays the character list and handles bulk changes.
- **Profile transfer.** [ProfileArchive.swift](../Sources/ProfileArchive.swift) handles the portable file. [ProfileMerge.swift](../Sources/ProfileMerge.swift) applies import choices, and [RecordingComparison.swift](../Sources/RecordingComparison.swift) lets users compare matching recordings.
- **Offline voices.** [OfflineVoicePacks.swift](../Sources/OfflineVoicePacks.swift) lists the packs. [PackVoicePicker.swift](../Sources/PackVoicePicker.swift) handles preview and selection. [VoicePackInstaller.swift](../Sources/VoicePackInstaller.swift) manages installation.
- **Speech queue and playback.** [SubtitleReader.swift](../Sources/SubtitleReader.swift) connects capture, the active profile, and speech. [SubtitleQueue.swift](../Sources/SubtitleQueue.swift) manages the queue, and [SubtitleVoice.swift](../Sources/SubtitleVoice.swift) plays the audio through [LinePlayer.swift](../Sources/LinePlayer.swift). [SileroPauseFilter.swift](../Sources/SileroPauseFilter.swift) shortens quiet intervals during automatic Game-mode playback. [Synthesis workers](../Voice/) run the local models.

## Build and test

Run these commands from the project root on an Apple silicon Mac with the Xcode Command Line Tools installed. The native test script also uses ripgrep (`rg`) and needs an unlocked desktop for window checks. The Python tests use Python 3.

| Task | Command or instructions |
| --- | --- |
| Build the app for local testing | `./build.sh` → `build/Subtitle Reader.app` |
| Build the app and installer | `./package.sh` → `build/Subtitle Reader.app` and `build/Subtitle Reader.dmg` |
| Read the app version | `plutil -extract CFBundleShortVersionString raw -o - "build/Subtitle Reader.app/Contents/Info.plist"` |
| Read the app’s build number | `plutil -extract CFBundleVersion raw -o - "build/Subtitle Reader.app/Contents/Info.plist"` |
| Run the Swift suites and standard integration checks, including the English and Russian library UI | `bash Tests/Integration/check-dialogue-library.sh` |
| Include live ScreenCaptureKit and OCR preview on a generated window in both languages (requires Screen Recording access) | `SUBTITLE_TEST_LIVE_PREVIEW=1 bash Tests/Integration/check-dialogue-library.sh` |
| Check live and cached playback with Silero in each language | [Voice scenes, required packs and timing logs](../Tools/voice-benchmark/README.md#replaying-the-scenes-through-the-mac-audio-player) |
| Time captions from a live window to their voice in each language (needs the Silero packs, no Screen Recording access, about 75 s per language) | `bash Tests/Integration/check-subtitle-latency.sh <output directory>` |
| Check character playback assignments and profile persistence | `bash Tests/Integration/check-character-playback.sh` |
| Replay the Russian story scene at 8 Hz and check both audio paths | [82-second scene](research/performance-build112.md#repeat-the-gameplay-check) · [Short scene](research/performance-build111.md#repeat-the-gameplay-check) |
| Build the baseline and current OCR replay tools | `bash Tests/RemotePlay/build-replay.sh "$(mktemp -d)" v1.4.0` |
| Check OCR error counts and latency calculations | `python3 -m unittest discover -s Tests/RemotePlay -p 'test_*.py'` |
| Check voice workers and Qwen dialogue preparation | `python3 -m unittest discover -s Tests -p '*Tests.py'` |

Each successful default build replaces the entire `build/` directory, including hidden files. Keep recordings and experiments in `samples/` or elsewhere. If compilation or packaging fails, the previous output stays in place.

To test recognition on gameplay frames, see [Reproducing the tests in the OCR report](remote-play-ocr.md#reproducing-the-tests). It lists the baseline versions, annotation format, and replay commands.

Check the local installer with `hdiutil verify "build/Subtitle Reader.dmg"`. The [published checksum](progress.md#verification-results) applies to the downloaded release asset `Subtitle-Reader.dmg`. Rebuilding locally can produce a different disk image.

### Historical checks for version 1.5.0 (39)

- We built `ReaderCore` with `-enable-testing` and ran 17 separate Swift suites from `Tests/*Tests.swift`. They cover subtitle confirmation, the queue, saved capture settings, routing, profile migration, export, and voices. To run one suite, add `@testable import ReaderCore` to a test copy and compile it with the flags from the [bulk playback settings check](../Tests/Integration/check-character-playback.sh).
- We ran `CharacterPlayback.swift` and `WindowSelection.swift` from `Tests/Integration` against the same module. We checked that bulk settings persisted and tested the L2 region preview in Russian and English, including help, gestures, Enter, and Escape.
- We ran 22 Qwen dialogue preparation tests and three OCR and audio evaluation tests. For runs with real models, annotations, and timestamps, see the [capture report](remote-play-audio.md) and [NPC dialogue report](npc-dialogue-audio.md).
- We reran Apple Vision on 100 frames from 00:24–00:44 in the December 2 recording. Build 39 confirmed all 11 lines. The text, names, and order matched the 1.4.0 baseline log. [Scene and frame extraction command](remote-play-audio.md#phone-call-and-passersby-december-2-2026)
- We built a local DMG with `package.sh`, verified the image with `hdiutil verify`, checked the mounted app’s signature with `codesign --verify --deep --strict`, and read version 1.5.0 (39) from its `Info.plist`. The packaged VoxCPM2 synthesized two female tourist lines. The PCM output matched the verified build 38 samples byte for byte.
