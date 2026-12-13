# Build 110 performance comparison

December 13, 2026 · Subtitle Reader 1.7.2 · Apple M5 Pro, 48 GiB · macOS 27.2.1

**The first line scheduled in about 150 ms when the reader had five seconds to prepare Silero.** In a rapid exchange the new queue finished 15 of 16 cached lines across both languages, up from 13. With live synthesis it finished 14 of 16, up from 13. Busy scenes still take longer than isolated lines.

## What changed

- [The reader](../../Sources/SubtitleReader.swift) can start a selected Silero voice before a capture source is saved. It checks language, gender and character choices before warming models for capture. It renews the idle timer on Start and checks the requested workers before reporting warm-up complete. Library-only profiles skip synthesis.
- [Game pacing](../../Sources/SubtitleQueue.swift) ramps up earlier on standard voices. When prioritizing the cast, background chatter alone cannot accelerate a foreground reply. The current line still finishes, with a maximum boost of 50%, a 2× cap and the existing three-second deadline for waiting dialogue. Reply reservations use measured warm startup times per engine and a separate allowance for library playback.
- [Capture](../../Sources/SubtitleCapture.swift) schedules work when a frame arrives. After a pause there is no periodic timer to wait for. Under load it coalesces frames and checks the estimated cost of a second Vision request against the sampling interval.
- [The player](../../Sources/SubtitleVoice.swift) uses the throwing playback API on macOS 27 with a compatible SDK. An output startup failure can then follow the normal playback error path. Older systems retain the original API.

## First line and warm-up

The comparison used isolated Game profiles with Silero selected, no saved capture and a silent audio output. The automatic test opened the reader, waited five seconds and injected the first station subtitle. The cold control disabled advance warm-up and submitted the line immediately. Times cover arrival of recognized text through first-buffer scheduling in milliseconds.

| Scenario | 109 RU | 110 RU | 109 EN | 110 EN |
| --- | ---: | ---: | ---: | ---: |
| Automatic warm-up, five seconds available | 3,610 | 149 | 3,052 | 159 |
| Forced cold start | 3,562 | 3,737 | 3,291 | 3,430 |
| Explicit wait for Silero readiness | 130 | 149 | 137 | 159 |

The automatic test found the worker unloaded in both original runs and ready in both updated runs. This moves startup work earlier. The model itself still takes about three seconds to load. Starting immediately, returning after idle expiry or encountering memory pressure can still incur that cost. The automatic test injected text directly while recognition was warming.

## Timed dialogue

[VoiceScenePlayback](../../Tests/Integration/VoiceScenePlayback.swift) delivered the same [23 cues](../../Tools/voice-benchmark/scenes.tsv) per language in order. Station had five spaced lines. Junction had eight lines in four seconds. Market had four cast lines and six background lines. The cache phase invoked the critical-pressure handler after filling missing recordings. It required zero additional worker launches.

| Junction, eight cues | Completed 109 → 110 | Median queue wait, ms | Median to scheduling, ms | Median to scheduling for shared lines, ms |
| --- | ---: | ---: | ---: | ---: |
| Russian, live | 6 → 7 | 1,892 → 1,706 | 1,933 → 1,727 | 1,715 → 1,419 |
| English, live | 7 → 7 | 1,980 → 1,570 | 2,017 → 1,597 | 1,827 → 1,458 |
| Russian, cached | 6 → 7 | 1,809 → 1,656 | 1,814 → 1,661 | 1,814 → 1,512 |
| English, cached | 7 → 8 | 1,927 → 1,672 | 1,934 → 1,674 | 1,934 → 1,474 |

The shared-line column uses the same fixture rows in both runs, respectively 5, 6, 6 and 7 lines. Counts and identity both matter. English live playback kept row 7 in place of row 8. The slowest English cached start rose from 2,678 to 2,874 ms while completing all eight. Across both languages, live and cached runs recorded six deadline expirations before and three after.

All station lines and all four foreground market lines played in both versions. Each market run also played one background line. Market medians fell from 774 to 518 ms (RU live), 1,216 to 1,011 ms (EN live), 735 to 469 ms (RU cached) and 1,103 to 904 ms (EN cached). Individually, 23/23 recordings completed in each language. Their medians changed from 10 to 7 ms (RU) and 7 to 9 ms (EN).

The [timing parser](../../Tools/voice-benchmark/reader_latency.py) now separates expiry counts from scheduled buffers. The updated runs attributed all 81 cache starts correctly and attached an occurrence ID to each dialogue start. A separate playback test checked an explicitly selected library file, a natural cache hit and new synthesis.

## Memory and processing cost

| Measurement | Before | After |
| --- | ---: | ---: |
| IDs retained after 250 library-only plays | 250 | 64 |
| IDs after Stop | 0 | 0 |
| Objects still alive after 100 teardown cycles | 0/500 | 0/500 |
| Movie queue drain, 1,000 items | 1.35 ms | 0.12 ms |
| Movie queue drain, 5,000 items | 39.82 ms | 0.54 ms |
| Idle app and OCR helper at 30 s | 57.0 + 35.5 MiB | 56.9 + 37.1 MiB |
| Idle CPU, seconds 20–30, percent of one core | 1.15% | 1.13% |

The library test used a silent 40 ms recording with unique IDs. A duplicate of occurrence 220 after play 250 was suppressed. The window covers 64 recent admissions. The separate teardown harness reported zero leaks in both builds. Queue drain is the median of five in-memory FIFO runs with no audio. Idle measurements used separate app copies with fresh identifiers and no saved source.

Two imports per version used a generated TSV of 120,000 English rows without audio. The final imports took 1.20–1.22 s. Over 1,000 library-only receives per run, P95 changed from 0.45–0.72 to 0.37–0.39 ms. All history writes completed. Search with no match still took about 36 ms. The test excluded simultaneous bulk imports.

### Isolated speech engines

The [worker benchmark](../../Tools/voice-benchmark/measure.py) used the same two cycles of 23 Russian cues per worker as the [original audit](performance-build109.md#voice-workers). Warm samples exclude the first request. Peaks are separate per-process footprints.

| Voice | Warm first PCM P50, ms | P95, ms | Peak MiB |
| --- | ---: | ---: | ---: |
| macOS Milena | 6.85 → 6.99 | 9.26 → 10.64 | 9.0 → 9.3 |
| Silero | 20.07 → 21.27 | 25.04 → 28.81 | 946.0 → 950.2 |
| VoxCPM2 | 493.42 → 480.87 | 849.17 → 811.86 | 3,876.5 → 3,829.9 |

The worker implementations and weights were unchanged. The small differences reflect run-to-run variation. Silero expired after 60.012 seconds idle and produced 48,600 PCM bytes both before and after restart.

## OCR and recovery

The same 60 recorded club crops were decoded before timing. Each run used one initial pass and ten measured passes. The second comparison reversed the order of the builds. All 44 completed passes found the same 14 labeled intervals, with one character edit in 379 and zero speaker errors, duplicate events or extras. These are repeated observations of one scene.

| Replay | First unprepared frame | Warm frame P50 / P95, ms | Frames above 125 ms | Modeled confirmation P50, ms |
| --- | ---: | ---: | ---: | ---: |
| 109, first run | 376 ms | 46.63 / 60.63 | 0/600 | 251.39 |
| 110, first run | 327 ms | 44.63 / 75.63 | 12/600 | 249.96 |
| 110, second run | 247 ms | 44.34 / 56.20 | 0/600 | 249.29 |
| 109, second run | 32.60 s | 63.21 / 143.70 | 47/600 | 275.57 |

**The results do not establish that the Vision startup pause is fixed.** The 109 retest needed a fresh launch after a Vision error before frame one. System caches and parallel workloads varied. Across the two runs, 47/1,200 warm frames exceeded the interval on 109 and 12/1,200 on 110. All 12 on 110 used just one Vision call. The first pair had a worse P95 on 110. The replay measures processing after decode and bypasses the live frame scheduler.

The first implementation stopped all cold requests after eight seconds. That interrupted normal Vision preparation in the native test. The [final watchdog](../../Sources/OCRWorker.swift) instead limits a blocked first-frame write to eight seconds and allows up to 60 seconds total for a cold request. The warm deadline remains five seconds. The blocked preparation test recovered in 8.54 s and cancellation took 0.26 s. Slow requests log the total time, time inside Vision and cumulative frame replacements.

## Verification and limits

- Compared an optimized copy of the local 109 sources before the edits with 110 on the same Mac. The temporary copies mirrored the reader’s timing messages to standard output. The [parser](../../Tools/voice-benchmark/reader_latency.py) matched them to completed fixture rows. Times sum integer milliseconds and may undercount by less than 4 ms. P95 uses nearest rank.
- The native suite ran with `SUBTITLE_TEST_LIVE_PREVIEW=1 bash Tests/Integration/check-dialogue-library.sh`. Both languages passed live capture of a generated window, selection, import, playback and recovery after a forced OCR stall. The final player also passed a repeat of the live test and `DialogueAudioTests --real-voice`. All 29 Python checks passed.
- An intermediate run lost the audio output cycle and timed out during isolated playback. The comparison uses complete reruns. The device failure itself was not reproduced on demand. No test measured output-device latency, live console gameplay or a multi-hour gaming session.
- `./package.sh` produced the local installer. Its image checksum and the mounted app's deep signature passed. The mounted app and the local copy both reported 1.7.2 (110).
