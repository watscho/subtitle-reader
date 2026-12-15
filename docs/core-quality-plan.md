# Playback quality and performance plan

Updated December 15, 2026 · [1.7.5 release checks](progress.md#verification-results) · [Performance reports by build](README.md#performance-reports)

The first goal is to hear complete, correctly voiced dialogue while it is relevant. Prioritize recognition, playback and resource use before adding inputs, translation or controls. Revisit later milestones once the core checks pass on independent scenes.

## Evidence for 1.7.4

The [last development comparison](research/performance-build123.md#main-comparison) used builds 122 and 123. Both played 98/98 expected lines from four excerpts without repeats. Across 96 timed pairs, median time from sampled onset to audio scheduling fell from 175 to 103 ms. Two starts still exceeded one second on build 123. A recovered line delayed the next reply by up to 1.75 s in a separate control.

- **Recognition.** [Consecutive slow reads](research/performance-build123.md) improved from 6/30 to 30/30 confirmations of one brief line. Test bursts that exceed two saved crops and irregular delivery from a live window. Separate cold compiler stalls from suspended processes.
- **Speech.** Check [shortened Silero pauses](research/performance-build120.md) and [transitions between adjacent lines](research/performance-build122.md) by listening at the device output. Include late replies after a long recording.
- **Memory.** The [two-hour comparison](research/performance-build119.md) found no growing backlog of audio buffers. Vision retained identifiers until the worker exited. Repeat the long test with the new capture queue, profile switches and memory warnings.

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
2. Use the [same four gameplay excerpts and time ranges](research/performance-build113.md#four-russian-gameplay-excerpts) for regression checks. For a shorter test, follow the [82-second replay instructions](research/performance-build112.md#repeat-the-gameplay-check). Turn off YouTube captions. Use the game's Russian text and speaker names. Keep the frame size, subtitle crop and sampling times fixed across builds. Keep the clip outside the repository. Compare against manually inspected frames, since the channel commentary is also in the transcript.
3. Replay the same confirmed events into both players. Report the time to detect text, time waiting in the queue, first PCM and scheduling separately. Report matched-line latency and all outcomes together. List dropped, expired, repeated and incorrectly routed lines, including which ones changed. Track intentional crowd suppression separately.
4. For a screen-to-sound claim, measure first visible subtitle through actual output on a shared clock. A replay of decoded frames omits display capture. A player callback omits the output device. A video replay cannot measure console transport. Keep offline, local window and live console results separate.

The third excerpt includes both the 28-line replay and the original 11-line test. Count it once when measuring coverage. Check intelligibility up to the 2× limit and add an independent scene with rapid cuts, faint lettering and one-word replies before changing the speed or recognition limits again.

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

- Verify that [preparing the next Silero reply](research/performance-build118.md) still respects corrections, voice changes and profile switches. Compare the estimated remaining audio with the actual transition and recheck the [earlier advance-synthesis regression](npc-dialogue-audio.md).
- Prototype gradual attenuation of the selected game's original audio via [Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). Verify that unrelated apps keep their volume and the game recovers after Stop, failure or output changes.
- Evaluate two speakers at once only where the original lines genuinely overlap. Compare intelligibility, timing, and the number of completed foreground lines against a single voice at a time.

## 3. Research and later features

- Prefer an on-screen name, then an unambiguous catalogue match. Investigate speaker recognition from game audio for unresolved lines. Never delay a known speaker to collect a voice sample. Test short speech, music, noise and unknown speakers.
- Separately, test matching original audio fingerprints to specific recordings. Include repeated text with different takes, compression, and negative examples. Require reliable rejection of uncertain matches before using audio alone.
- Revisit automatic region selection, a compact player, visible timing diagnostics, local translation, console clients and OBS integration after the core checks. Compare workflows with [Har Play's LiveDub demonstration](https://www.youtube.com/watch?v=vyllzf4pcO8). Its on-screen examples do not establish a performance baseline for either app.
