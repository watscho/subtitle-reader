# Playback quality and performance plan

December 13, 2026 · [Build 110 baseline](research/performance-build110.md) · [Build 111 gameplay and queue tests](research/performance-build111.md) · [Build 112 extended replay](research/performance-build112.md)

The first goal is to hear complete, correctly voiced dialogue while it is relevant. Prioritize recognition, playback and resource use before adding inputs, translation or controls. Revisit later milestones once the core checks pass on independent scenes.

## 1. Stabilize the existing reader

| Work | How to check it |
| --- | --- |
| Keep the first line responsive | Time cold launch, ready workers, the first natural cache hit in a large directory and explicit library playback separately. Check worker launches after Stop, idle expiry and critical memory pressure. |
| Preserve dialogue during a rush | Account for the playing recording's duration, the age of pending replies, each voice's tempo and the remaining time before expiry. Keep natural pauses in quiet scenes. Confirm that the last word plays and that no line is repeated to catch up. |
| Choose the right text and voice | Check names, short replies, overlapping rows, partial captions, corrected labels, repeated dialogue and two takes with identical text. Score the final spoken line, including speaker and language. Check foreground, crowd, objectives, L2 and mute separately. |
| Keep recognition predictable | Measure time to first successful Vision request, frame replacement, recovery from a stalled helper, and warmed P50 and P95 per crop. Test a new scene before tuning thresholds. |
| Protect sound quality | Listen to matched excerpts at the same output level. Review stress, intonation, clipped endings, harsh consonants and loudness jumps between takes. Compare accelerated and original playback, especially for short answers. |
| Bound CPU and memory | Measure idle, sustained speech, a large library, switching profiles and repeated Start/Stop. Check a long session for retained objects, worker growth and cleanup after Stop. Record peak and settled memory separately. |

### Test set and measurements

1. Run [Station, Junction and Market](../Tools/voice-benchmark/scenes.tsv) in Russian and English with the same voice assignments, hardware and speed. Exercise warm synthesis, saved audio and isolated playback. Alternate the build order and retain fixture row IDs. See the [benchmark instructions](../Tools/voice-benchmark/README.md).
2. For repeatable gameplay, start with [Kuplinov's GTA 6 Part 03, 16:04–17:26](https://www.youtube.com/watch?v=xzBwLrp3IJI&t=964s). Turn off YouTube captions. Use the game's Russian text and speaker names. Keep the frame size, subtitle crop and sampling times fixed across builds. Keep the clip outside the repository. Compare against manually inspected frames, since the channel commentary is also in the transcript.
3. Replay the same confirmed events into both players. Report the time to detect text, time waiting in the queue, first PCM and scheduling separately. Report matched-line latency and all outcomes together. List dropped, expired, repeated and incorrectly routed lines, including which ones changed. Track intentional crowd suppression separately.
4. For a screen-to-sound claim, measure first visible subtitle through actual output on a shared clock. A replay of decoded frames omits display capture. A player callback omits the output device. A video replay cannot measure console transport. Keep offline, local window and live console results separate.

The extended replay contains 28 lines and overlaps the original 11-line test. Treat these as one source. Build 112 kept all eight Junction replies in both languages with warmed synthesis and cached audio in the isolated test. Check intelligibility near 1.96× and measure an independent scene with rapid cuts, faint lettering and one-word replies before changing the speed or recognition limits again.

### Proposed targets

| Metric | Target |
| --- | ---: |
| Visible subtitle to audible start with a prepared recording, quiet scene, median | < 300 ms |
| Same interval with a warmed live voice, quiet scene, median | < 450 ms |
| Visible subtitle to audible start in fast exchanges, median | < 800 ms |
| Missed story lines per eligible visible story line | < 1% |
| Extra plays of the same occurrence per eligible visible line | < 0.5% |
| Correct voice assignments per labeled line with an expected voice | > 98% |

Report P95, scene, language, sample size, hardware, voice and cache state alongside medians. A short scene is a regression check. Establish rates on independent scenes with enough examples to resolve the target. Reject lower latency obtained by losing dialogue, clipping audio, swapping speakers or speeding through quiet passages.

## 2. Improve synchronization after the baseline is reliable

- Estimate queued takes by their actual duration when available. Test bounded preparation of the next confirmed recording, cancel on correction or profile change, and check the [earlier advance-synthesis regression](npc-dialogue-audio.md).
- Prototype gradual attenuation of the selected game's original audio via [Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). Verify that unrelated apps keep their volume and the game recovers after Stop, failure or output changes.
- Evaluate two speakers at once only where the original lines genuinely overlap. Compare intelligibility, timing, and the number of completed foreground lines against a single voice at a time.

## 3. Research and later features

- Prefer an on-screen name, then an unambiguous catalogue match. Investigate speaker recognition from game audio for unresolved lines. Never delay a known speaker to collect a voice sample. Test short speech, music, noise and unknown speakers.
- Separately, test matching original audio fingerprints to specific recordings. Include repeated text with different takes, compression, and negative examples. Require reliable rejection of uncertain matches before using audio alone.
- Revisit automatic region selection, a compact player, visible timing diagnostics, local translation, console clients and OBS integration after the core checks. Compare workflows with [Har Play's LiveDub demonstration](https://www.youtube.com/watch?v=vyllzf4pcO8). Its on-screen examples do not establish a performance baseline for either app.
