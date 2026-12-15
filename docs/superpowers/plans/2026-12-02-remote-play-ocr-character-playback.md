# Implementation plan for Remote Play OCR and bulk character playback settings

This is the December 2 implementation record. For current behavior, see [Remote Play OCR](../../remote-play-ocr.md#how-recognition-works) and [character playback](../../game-mode.md#mix-foreground-and-background-voices). The [quality plan](../../core-quality-plan.md) tracks further work.

**Goal.** Improve the accuracy of spoken GTA subtitles when image quality drops, and let users change playback mode for several characters in one action.

**Architecture.** The two changes can ship independently. OCR uses the existing capture pipeline, second pass and line confirmation. Bulk editing uses the existing playback rules and the active profile's storage.

**Stack.** macOS, SwiftUI, ScreenCaptureKit and Apple Vision with Core Video. The test harness uses Python and FFmpeg.

**December 2 evaluation.** The local build included bulk character settings with the existing 1.4.0 OCR. On a held-out recording, all three modes read 7/7 lines and missed one period in 145 characters. The experimental processing is preserved under the local tag `archive/remote-play-ocr2-experiment`. [OCR results](../../remote-play-ocr.md) · [Time to first audio](../../remote-play-audio.md)

A second independent test used a fresh recording from 13:35:20. Each mode confirmed 80/81 lines. Across both independent recordings, each mode had 36 edits in 2062 characters. The new recording never triggered the built-in frame fusion filter. Assessing the gain under moderate and severe natural degradation still requires a scene with visible artifacts on the subtitle text. [New recording and release decision](../../remote-play-ocr.md#halifax-chase-december-2)

## Constraints

- Each profile has one Remote Play switch. The app chooses how much processing to apply.
- Keep the current confirmation deadline for short lines. Use only the current frame and frames already captured. Two passes over one frame count as one observation.
- The four bulk playback modes use the existing `GameCharacter.Playback` type. Each character keeps their voice, status, gender and aliases.
- The minimum relative improvement is a 15% reduction in character error rate (CER) from standard OCR 1.4.0. Below that threshold, ship bulk settings with OCR 1.4.0.

## Cases to check

| Scenario | What to check |
| --- | --- |
| Two characters say “Беги!” (“Run!”) in succession, with a change in subtitle color | Step 2, result and confirmation time for each event |
| The window, region or profile changes during a degraded frame | Step 2, history reset |
| OCR improves average CER but misses short lines or creates a duplicate | Step 4, separate metrics for each outcome |
| A list filter hides a selected name, or another profile contains the same ID | Step 3, selection scope |
| Selected characters have different personal voices and one inherits its playback mode | Step 3, mode change and profile reload |

## 1. Freeze the recordings and establish the 1.4.0 baseline

- [ ] Find complete, previously unused scenes with natural image degradation in the existing original recordings. Before tuning filters, record intervals, quality, capture region, names and text in local annotations using the format accepted by `Tests/RemotePlay/score.py`. Assign different scenes to development and final evaluation, keeping adjacent segments of the same dialogue out of separate sets. Retain a clean scene and empty intervals for regression checks.
- [x] Add a fresh gameplay session. The full recording from 13:35:20 was checked at original quality. Testing two levels of degradation remains open in the preceding item.
- [x] Account for the historical `baseline` binary in `Tests/RemotePlay/build-replay.sh`, which was built from v1.3.0. Build the harness from a clean v1.4.0 tag and the candidate harness in separate directories. Run the **candidate binary from tag v1.4.0** in `off` and `remote` modes for the two controls. Record the SHA, capture region, language, 5 Hz sampling rate, warm-up state and voice settings for every branch.

**Completion criteria.** The same inputs reproduce both 1.4.0 controls. For each scene, record the counts of lines, short lines and characters. Include the source and interval in the results table. Keep errors from the controls out of candidate tuning.

## 2. Select and integrate OCR processing on development scenes

- [x] Compare the existing tone curve with CLAHE and mild sharpening, a bright-text mask that preserves colored speaker names, and fusion of two or three captured frames of a stable subtitle. Use identically decoded frames and a paired unfiltered control with `Tests/RemotePlay/variants.py` and `score.py`. Count errors in the final line and speaker name.
- [x] In `Sources/SubtitleCapture.swift` and `Sources/RemotePlayFrames.swift`, integrate only variants that help on the development scenes. Preserve the standard first pass, original colors for speaker-label selection, the two-request Vision limit and the 115 ms deadline check before a retry. Use the available result if a newer frame is pending or the time budget is spent. For fusion, keep a bounded history of the capture region and clear it when the scene, speaker, geometry or session changes.
- [x] Extend `Tests/RemotePlayFramesTests.swift` and the sequence in `Tests/RemotePlay/Cues.swift` to cover the scenarios in the table. Compare the frames on which short lines are confirmed with 1.4.0. Check behavior with the switch off and after reopening a profile.

**Completion criteria.** The selected variant works through normal capture with one switch. In the sequence with two “Беги!” commands, both speaker labels are preserved and each command is confirmed on the same frame as before. Clearing the history removes text from the previous window. Freeze the candidate before reviewing the final results.

## 3. Add bulk character settings in parallel with OCR work

- [x] Prepare three records in `Tests/CharacterVoiceTests.swift`, giving two characters different personal voices. For each of the four modes, verify that only the two selected records change, their other fields are preserved and another profile is unaffected. Test repeated application, an empty selection and persistence after reload. With `.automatic`, the `playback` field returns to `nil`.
- [x] In `Sources/CharacterLibrary.swift`, add the bulk overload `setPlayback(_ playback: GameCharacter.Playback, ids: Set<String>)`, delegating the rules to the single-character method. Add the bulk entry point `setCharacterPlayback(_ playback: GameCharacter.Playback, ids: Set<String>)` in `Sources/SubtitleReader.swift`. Update state and save once per action.
- [x] In `Sources/CharacterSettingsView.swift`, allow users to select multiple visible records and apply one mode. Show the selection count and clear the selection on a profile or language change. After filtering, apply the mode only to selected IDs that remain visible. Use the existing English and Russian mode names.
- [x] In the Characters window, test all four actions, including a return to **Auto**. Test search, profile changes and an app restart. On the next line, verify that **Muted** characters and **Background** characters at 0% volume are skipped by the queue and their assigned voices are preserved.

**Completion criteria.** These cases pass in both the model and the UI. Single-character editing works, and the result persists across a restart. This change can be built independently of the experimental OCR.

## 4. Compare three modes on held-out scenes

- [x] Use `Tests/RemotePlay/measure.py` and `score.py --annotations` to run standard OCR 1.4.0, the shipping Remote Play mode from 1.4.0 and the frozen candidate. Compare results by scene and across all scenes. Calculate aggregate CER as total edits divided by total reference characters. As in the existing scorer, a missed line counts for its full length.
- [x] Calculate `1 − candidate CER / standard 1.4.0 OCR CER` using unrounded values. Relative improvement is undefined when the baseline CER is zero. Show absolute counts. If the entire control set has zero errors, collect additional independent footage for the release decision.
- [x] Compare short-line recall, speaker errors, extra events, duplicates and P50/P95 from subtitle appearance to both confirmation and first audio. For audio, use the method in `docs/remote-play-audio.md` with identical voices, speed and queue settings. Repeat timing under comparable conditions. Check startup after **Ready** and a clean recording. Report discrepancies and variation between runs.

**Completion criteria.** Document comparable results for all three modes and a release decision in `docs/remote-play-ocr.md`. For mixed results, the proposed rule is to defer the new OCR if it introduces misses, name errors, duplicates or a reproducible increase in latency. If the final run informs further tuning, use different scenes for the next independent test.

## 5. Verify what ships

- [x] Build both features if the candidate meets the 15% threshold and passes the checks. If the improvement is smaller or the independent result remains unconfirmed, build bulk character settings on top of the shipping OCR. Keep the OCR changes separate so the release decision does not depend on a hidden switch.
- [x] Update `CHANGELOG.md`, `docs/game-mode.md` and the description of the shipping mode. Run `./build.sh` and open `build/Subtitle Reader.app`. Check an existing profile, access to all four modes, retention of personal voices and reading after **Ready**.

**Completion criteria.** Verify the actual shipping build and check that the changelog describes its capabilities. Record the application path and the OCR version included in the build.
