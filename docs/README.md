# Subtitle Reader documentation

Start with [project progress](progress.md) and the [playback quality and performance plan](core-quality-plan.md). The current priority is reliable dialogue from the first visible subtitle through playback.

| Question | Guide |
| --- | --- |
| Which Macs can run the app, and what does voice setup require? | [Minimum system requirements](../README.md#minimum-system-requirements) |
| How do I install the app, choose voices, and start reading subtitles? | [User guide](../README.md) |
| How do I set up game profiles, characters, personal voices, and background speech? | [Game mode](game-mode.md) |
| How do I import bilingual subtitles, preview a voice or manage recordings in bulk? | [Dialogue library](dialogue-library.md) |
| How does bulk dubbing reuse prompts and reduce model tokens? | [Dubbing workflow and token budget](dubbing-workflow.md) |
| How did the OCR methods compare, and why did we keep the current one? | [PS Remote Play OCR evaluation](remote-play-ocr.md) |
| How do we test the reader on recorded gameplay without starting PS Remote Play? | [Build 112 extended gameplay and fast exchanges](research/performance-build112.md) |
| Where does playback slow down, repeat text or consume memory? | [Vision recovery and consecutive slow reads on 123](research/performance-build123.md) · [Silero transitions and one-frame subtitles on 122](research/performance-build122.md) · [Brief subtitles under load and long waits on 121](research/performance-build121.md) · [Silero pauses and reply latency on 120](research/performance-build120.md) · [Memory warnings and sustained playback on 119](research/performance-build119.md) · [Preparing the next reply and testing memory on 117 and 118](research/performance-build118.md) · [OCR startup, overlapping replies and sustained load on 114 and 117](research/performance-build117.md) · [Builds 113 and 114 on the same frames](research/performance-build114.md) · [Build 113 audit](research/performance-build113.md) · [Build 112](research/performance-build112.md) · [Build 111](research/performance-build111.md) · [Build 110](research/performance-build110.md) · [Build 109 audit](research/performance-build109.md) |
| How did we check L2, duplicate lines, speech queue behavior, and pronunciation? | [NPC dialogue and voice comparisons](npc-dialogue-audio.md) |
| How did earlier scenes perform with different capture regions? | [Gameplay scenes and baseline measurements](research/gta-vi-game-optimization-ru.md) |
| How much memory does each voice use during dense game dialogue? | [Build 71 comparison and playback checks](research/voice-memory-build71.md) · [Build 70 baseline](research/voice-memory-queues.md) |
| What caused the speech memory spikes, and how did 1.5.2 fix them? | [Voice memory and playback fixes](research/voice-memory-postmortem.md) |
| How long does it take to schedule the first audio buffer after a subtitle appears? | [GTA speech latency](remote-play-audio.md) |
| What changed in each release, and how did the voice models compare on speed? | [Changelog and voice benchmarks](../CHANGELOG.md) |
| What stages and acceptance criteria did we use for OCR and bulk character playback settings? | [Validation plan and results](superpowers/plans/2026-12-02-remote-play-ocr-character-playback.md) |


## Source code

- **Capture and OCR.** [SubtitleCapture.swift](../Sources/SubtitleCapture.swift) processes captured frames. The bundled [OCR helper](../OCR/ReaderOCR.swift) runs Apple Vision. [Recovery after a stalled request](remote-play-ocr.md#recovery-after-a-stalled-request) covers deadlines and the live regression test. [RemotePlayFrames.swift](../Sources/RemotePlayFrames.swift) handles Remote Play frames. [SubtitleGate.swift](../Sources/SubtitleGate.swift) decides when to confirm a subtitle.
- **Profiles and characters.** [GameProfiles.swift](../Sources/GameProfiles.swift) stores game settings. [CharacterLibrary.swift](../Sources/CharacterLibrary.swift) manages names, aliases, and assignments. [CharacterSettingsView.swift](../Sources/CharacterSettingsView.swift) displays the character list and handles bulk changes.
- **Profile transfer.** [ProfileArchive.swift](../Sources/ProfileArchive.swift) handles the portable file. [ProfileMerge.swift](../Sources/ProfileMerge.swift) applies import choices, and [RecordingComparison.swift](../Sources/RecordingComparison.swift) lets users compare matching recordings.
- **Offline voices.** [OfflineVoicePacks.swift](../Sources/OfflineVoicePacks.swift) lists the packs. [PackVoicePicker.swift](../Sources/PackVoicePicker.swift) handles preview and selection. [VoicePackInstaller.swift](../Sources/VoicePackInstaller.swift) manages installation.
- **Speech queue and playback.** [SubtitleReader.swift](../Sources/SubtitleReader.swift) connects capture, the active profile, and speech. [SubtitleQueue.swift](../Sources/SubtitleQueue.swift) manages the queue, and [SubtitleVoice.swift](../Sources/SubtitleVoice.swift) plays the audio. [Synthesis workers](../Voice/) run the local models.

## Build and test

Run these commands from the project root on an Apple Silicon Mac with the Xcode Command Line Tools installed.

| Task | Command or instructions |
| --- | --- |
| Build the app for local testing | `./build.sh` → `build/Subtitle Reader.app` |
| Build the installer | `./package.sh` → `build/Subtitle Reader.dmg` |
| Read the app’s build number | `plutil -extract CFBundleVersion raw -o - "build/Subtitle Reader.app/Contents/Info.plist"` |
| Run all Swift suites and native integration checks, including the English and Russian library UI | `bash Tests/Integration/check-dialogue-library.sh` |
| Include live ScreenCaptureKit and OCR preview on a generated window in both languages (requires Screen Recording access) | `SUBTITLE_TEST_LIVE_PREVIEW=1 bash Tests/Integration/check-dialogue-library.sh` |
| Check character playback assignments and profile persistence | `bash Tests/Integration/check-character-playback.sh` |
| Replay the Russian story scene at 8 Hz and check both audio paths | [82-second scene](research/performance-build112.md#repeat-the-gameplay-check) · [Short scene](research/performance-build111.md#repeat-the-gameplay-check) |
| Build the baseline and current OCR replay tools | `bash Tests/RemotePlay/build-replay.sh "$(mktemp -d)" v1.4.0` |
| Check OCR error counts and latency calculations | `python3 -m unittest discover -s Tests/RemotePlay -p 'test_*.py'` |
| Check voice workers and Qwen dialogue preparation | `python3 -m unittest discover -s Tests -p '*Tests.py'` |

To test recognition on gameplay frames, see [Reproducing the tests in the OCR report](remote-play-ocr.md#reproducing-the-tests). It lists the baseline versions, annotation format, and replay commands.

For the 1.6.0 installer and test results, see the [verification record](progress.md#verification-results).

### Historical checks for version 1.5.0 (39)

- We built `ReaderCore` with `-enable-testing` and ran 17 separate Swift suites from `Tests/*Tests.swift`. They cover subtitle confirmation, the queue, saved capture settings, routing, profile migration, export, and voices. To run one suite, add `@testable import ReaderCore` to a test copy and compile it with the flags from the [bulk playback settings check](../Tests/Integration/check-character-playback.sh).
- We ran `CharacterPlayback.swift` and `WindowSelection.swift` from `Tests/Integration` against the same module. We checked that bulk settings persisted and tested the L2 region preview in Russian and English, including help, gestures, Enter, and Escape.
- We ran 22 Qwen dialogue preparation tests and three OCR and audio evaluation tests. For runs with real models, annotations, and timestamps, see the [capture report](remote-play-audio.md) and [NPC dialogue report](npc-dialogue-audio.md).
- We reran Apple Vision on 100 frames from 00:24–00:44 in the December 2 recording. The current OCR confirmed all 11 lines. The text, names, and order matched the 1.4.0 baseline log. [Scene and frame extraction command](remote-play-audio.md#phone-call-and-passersby-december-2-2026)
- We built a local DMG with `package.sh`, verified the image with `hdiutil verify`, checked the mounted app’s signature with `codesign --verify --deep --strict`, and read version 1.5.0 (39) from its `Info.plist`. The packaged VoxCPM2 synthesized two female tourist lines. The PCM output matched the verified build 38 samples byte for byte.
