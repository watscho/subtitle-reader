# Subtitle Reader performance audit on build 109

December 13, 2026 · macOS 27.2.1 (26B131) · Apple M5 Pro · 15 logical cores · 48 GiB

**The largest recurring delay was waiting for the previous line to finish.** In the fast exchange, even saved audio waited a median of 1.82 s in Russian and 1.90 s in English. The same recordings scheduled in 8 ms when played individually. Loading Silero also delayed the first line by several seconds when it started on demand.

**No accumulating leak was confirmed in the lifecycle tests.** Library-only playback does retain one identifier per distinct recorded occurrence until the session ends. VoxCPM2 had the largest individual worker footprint at 3.79 GiB peak.

## Scope

Source links point to the [1.7.2 baseline](https://github.com/watscho/subtitle-reader/tree/v1.7.2) used for this audit. See [build 110](performance-build110.md) for the first fixes and [build 123](performance-build123.md) for later OCR deadlines and recovery.

The signed local app was 1.7.2 (109). Its deep signature check passed. Worker tests used the packaged executables and installed voice packs. Native tests used an optimized, testable copy of the then-current `main` sources at `b94ac8e` with local changes. Two extra print calls mirrored existing timing and expiry logs in the temporary copy. Tests used isolated profiles and sample data. No app or installer files changed.

The OCR, playback and worker tests measured separate stages. The gameplay input was recorded. There was no live PS Remote Play session, GPU trace, audio output measurement or multi-hour endurance run. The numbers below cannot be added to estimate screen-to-ear latency. Times are in milliseconds unless marked otherwise. P50 is the median and P95 uses the nearest rank. Memory is per-process physical footprint from macOS.

## Playback and skipped lines

[VoiceScenePlayback](../../Tests/Integration/VoiceScenePlayback.swift) injected [23 timed lines](../../Tools/voice-benchmark/scenes.tsv) per language into the reader with Game mode, cast priority, Silero and volume zero. Each cell gives **completed lines / submitted lines** and the median time from injection to scheduling the first buffer. This sums four integer timing fields, which can understate the interval by less than 4 ms. The timer excludes recognition and output-device latency.

| Scene | Language | On-demand start | Prewarmed | Cached only |
| --- | --- | ---: | ---: | ---: |
| Station, 3.5 s apart | RU | 5/5 · 995 | 5/5 · 58 | 5/5 · 12 |
| Station | EN | 5/5 · 1,470 | 5/5 · 82 | 5/5 · 8 |
| Junction, 8 lines in 4 s | RU | 6/8 · 1,891 | 6/8 · 1,897 | 6/8 · 1,830 |
| Junction | EN | 7/8 · 2,044 | 7/8 · 2,032 | 7/8 · 1,913 |
| Market, 4 cast and 6 background | RU | 5/10 · 804 | 5/10 · 807 | 5/10 · 717 |
| Market | EN | 5/10 · 1,205 | 5/10 · 1,256 | 5/10 · 1,072 |

Each column represents one sequence per language. Only the first station line started cold. A fresh run that waited for Silero readiness moved 2.90 s (RU) and 2.75 s (EN) ahead of the first cue. The first buffer then scheduled in 111 and 140 ms respectively, down from 3,382 and 3,987 ms. The [app already prewarms voices](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleReader.swift#L521) for a saved capture. Its readiness check can finish while a voice is still loading.

For cached playback the test filled the missing files and invoked the critical-pressure handler to disable generation without exhausting system memory. No new worker launched. All 23 files per language played individually with a median of 8 ms and P95 of 13 ms (RU) and 14 ms (EN).

At the junction the cached queue alone took 1,824 ms (RU) and 1,903 ms (EN) at P50. Two Russian lines and one English line expired in each run under the [three-second Game deadline](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleQueue.swift#L18). The Russian runs retained different lines, so these are scene summaries. At the market all four cast lines and one background line played in each run. These skips happened after the reader received the text.

## Voice workers

Run [measure.py](../../Tools/voice-benchmark/measure.py) with the installed packs and an empty output directory on an Apple silicon Mac.

```sh
out=$(mktemp -d)
python3 -B Tools/voice-benchmark/measure.py "$out" macos silero voxcpm2 --cycles 2 --stop-gib 12 --idle-seconds 5
```

Each worker ran separately for two cycles of 23 Russian requests. The first request started after readiness. Warm timings cover the other 45 requests through the first PCM bytes. Footprint excludes external system services. The harness kept workers alive and bypassed the reader's idle policy.

| Worker | Launch to ready | First request | Warm P50 / P95 / max | MiB after 23 / 46 | Peak MiB | MiB after 5 s idle |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| macOS Milena | 304 | 764 | 6.85 / 9.26 / 10.43 | 8.9 / 9.0 | 9.0 | 8.9 |
| Silero | 3,278 | 33 | 20 / 25 / 29 | 946 / 946 | 946 | 946 |
| VoxCPM2 | 3,421 | 567 | 493 / 849 / 873 | 3,232.6 / 3,176.9 | 3,876.5 | 2,911.3 |

In a separate [worker lifetime test](../../Tests/VoiceWorkerLifetimeTests.swift) with `--real-minute`, Silero unloaded after 60.012 s of inactivity. The requests before and after restart each produced 48,600 PCM bytes. The capture warm-up, memory pressure, pressure synthesis, queue and frozen OCR worker recovery checks passed.

## Recognition speed and accuracy

The [replay](../../Tests/RemotePlay/Replay.swift) used the December 4 club recording, frames 00190–00249, 2,480 × 400 pixels. A temporary harness decoded each PNG before timing, ran Remote Play recognition and subtitle confirmation, then reset history and the gate between passes. It ran the same 60 frames eleven times with one helper. The [scorer](../../Tests/RemotePlay/score.py) matched all 14 labeled intervals in every pass, with one character edit in 379, zero speaker errors, repeats or extra lines. This measures repeatability on one scene.

| Warm measurement | Samples | P50 | P95 | Max |
| --- | ---: | ---: | ---: | ---: |
| Vision calls including IPC per frame | 600 | 61.61 | 131.76 | 496.51 |
| Subtitle gate | 600 | 0.11 | 0.36 | 4.84 |
| Decoded crop through gate | 600 | 62.53 | 132.16 | 503.64 |
| Modeled visible onset to confirmation | 140 | 272.74 | 451.08 | 533.56 |

The scorer used 5 Hz recording timestamps plus processing time on the confirming frame. Replay ran without pacing, so the model omits carryover and frame replacement. **36 of 600 frames (6%) exceeded the [125 ms live capture interval](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleCapture.swift#L73)**. Of these, 29 used one Vision call and seven used two. All eight frames over 200 ms used a single call. Disabling second passes would leave most slow frames unexplained. The helper used 21.40 CPU seconds for the 600 warm frames, or 35.7 ms per frame.

The first unprepared frame took **28.71 s** inside the OCR request. This happened once. Three fresh helpers in the same session took 122–138 ms without preparation. Six more took 112–129 ms to prepare at 1,920 × 320 or 2,480 × 400, then 38–44 ms for the same real crop. System caches remained warm. The cause of the first delay is unresolved. The [worker timeout](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/OCRWorker.swift#L59) is 60 s initially and 5 s once warm.

## Memory, CPU and object lifetime

- **Idle app.** A temporary copy of the packaged GUI used a fresh bundle identifier, English and no saved capture. At 30 s the app used 57.0 MiB and its OCR helper 35.5 MiB. The combined CPU time over seconds 20–30 was 0.115 s, about 1.15% of one logical core. The helper exited with the app.
- **OCR replay.** The helper finished the first and last passes at 56.3 and 36.9 MiB respectively, peaked at 112.2 MiB and exited within the one-second stop check. The parent used 10.3 MiB at both checkpoints. The helper and stopped harness returned zero reported leaks.
- **Repeated teardown.** Across 100 create, receive and stop cycles, all 500 weak references to the reader, player, store, profile files and capture object cleared. The test used no live stream. After two seconds the process had three file descriptors, as at baseline, and used 10.6 MiB versus 8.5 MiB initially. `leaks` reported zero.
- **Audio controls.** `leaks` flagged 42 listener allocations (2,688 bytes) in the idle app. With stack logging, one, two and eight live players held 42, 84 and 336 bindings in AudioToolbox. Releasing them cleared the reports. A standalone three-band `AVAudioUnitEQ` showed 48 blocks after touching a band, still 48 after 1,500 switches and zero after release. This is consistent with active audio controls. Restricted processes limited inspection of allocation contents.
- **Library-only sessions.** A silent 40 ms recording played 250 times with distinct occurrence IDs. At each 50-line checkpoint the queue was empty and [the deduplication set](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleReader.swift#L1262) held every ID so far. After two seconds idle it held 250 IDs. [Stopping](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleReader.swift#L960) cleared it. The set holds UUIDs, so the observed cost is small but grows with session length.
- **Movie mode.** With audio disabled, draining 100, 1,000 and 5,000 synthetic queued items took 0.035, 1.72 and 112 ms total respectively (median of five trials). [Removing the first array item](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleQueue.swift#L156) shifts the rest. This matters primarily for extreme backlogs. Preserve playback order if changing the data structure.

## Dialogue library

The production TSV importer loaded 120,000 synthetic English lines without recordings in 1.53 s. The process peaked at 89.0 MiB and settled at 22.7 MiB after the test. These are local database calls with no concurrent import or UI rendering.

| Operation | Samples | P50 ms | P95 ms |
| --- | ---: | ---: | ---: |
| First 51 rows | 30 | 0.25 | 0.37 |
| 51 rows at offset 100,000 | 20 | 10.05 | 10.46 |
| Search with no match | 20 | 42.37 | 43.99 |
| Select all rows missing audio | 10 | 24.66 | 27.90 |
| Exact text correction lookup | 500 | 0.020 | 0.043 |
| Check for a missing recording | 500 | 0.125 | 0.196 |
| Receive a library-only line without audio | 1,000 | 0.56 | 3.24 |

All 1,000 history entries were present after a 15.7 ms write flush. The slowest receive call took 27.2 ms. [Text correction](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleReader.swift#L1488) and [recording lookup](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleReader.swift#L1857) run synchronously on the main actor. Check contention during bulk writes before moving this work off the main actor.

## Priorities for the next run

1. **Correct timing attribution first.** [The route label](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleReader.swift#L1441) reflects the selected path before [the PCM lookup](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/DialogueAudioSynthesis.swift#L217) resolves. All 79 forced cache starts (39 RU, 40 EN) logged `route=synthesis`. Log the resolved source and occurrence ID. [The parser](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Tools/voice-benchmark/reader_latency.py#L35) also counts expiry messages as starts. Replaying the mirrored messages as ordered NDJSON yielded 59 events for 55 RU starts and 59 for 57 EN starts. Filtering to `voice=` messages and counting expiries separately restored both runs.
2. **Measure the queue against dialogue coverage.** Compare [the fixed 130 ms startup estimate](https://github.com/watscho/subtitle-reader/blob/v1.7.2/Sources/SubtitleQueue.swift#L167) with measured times per voice and cache state. Track queue P95, expired lines and cast coverage together. Keep all four market cast lines and check whether the junction retains more than 6/8 RU and 7/8 EN without cutting off active speech.
3. **Investigate startup and slow frames.** Trace first launch, OCR preparation, voice readiness and first scheduled buffer in a live session. Count overwritten frames and separate worker launch, IPC and Vision time. Repeat across fresh logins to test the 28.71 s outlier.
4. **Bound session retention.** Evict occurrence IDs once late corrections can no longer refer to them. Repeat the library-only test with delayed duplicate captions, then run a multi-hour live session with periodic process, file descriptor and queue measurements.
