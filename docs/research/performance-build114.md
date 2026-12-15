# Subtitle timing on builds 113 and 114

December 15, 2026 · Subtitle Reader 1.7.3 · Apple M5 Pro, 48 GiB · macOS 27.2.1

[Per-line results](performance-build114-events.csv) · [Original audit](performance-build113.md) · [Playback goals](../core-quality-plan.md)

## Comparing the same frames

**All 48 dialogue lines visible on the fixed grid finished on both builds.** Build 114 removed all six menu announcements and corrected the one English voice assignment in Russian dialogue. Median time to the first scheduled buffer fell from 215 to 142 ms (34%) with warm Silero. P95 fell from 682 to 541 ms (21%). The largest delay remained close to 1.6 seconds. From cache, 41 of 47 lines started sooner. Median latency fell from 177 to 101 ms (43%). P95 fell from 633 to 465 ms (27%).

| Clip and interval | Visible lines | Completions, 113 → 114 | Extra starts, 113 → 114 | Live P50 / P95, ms, 113 → 114 |
| --- | ---: | ---: | ---: | ---: |
| [1 · 12:07–12:39](https://www.youtube.com/watch?v=uWcy5yQ9wvc&t=727s) | 13 | 13 → 13 | 0 → 0 | 218.6 / 1628.8 → 222.2 / 1584.5 |
| [2 · 44:10–44:35](https://www.youtube.com/watch?v=HGc7_joO3J0&t=2650s) | 2 | 2 → 2 | 6 → 0 | 363.6 / 533.8 → 158.3 / 174.9 |
| [3 · 16:04–17:26](https://www.youtube.com/watch?v=xzBwLrp3IJI&t=964s) | 28 | 28 → 28 | 0 → 0 | 224.6 / 682.1 → 130.5 / 541.0 |
| [4 · 12:17–12:39](https://www.youtube.com/watch?v=s0Q0mG750yU&t=737s) | 5 | 5 → 5 | 0 → 0 | 192.1 / 232.5 → 111.0 / 131.3 |

The four clips contain 161 seconds of gameplay. The first clip starts during a sentence. It counts toward completions but has no onset for timing. The latency sample is the same 47 other lines in both builds, including one that used the wrong language on 113. P50 is the ordinary median. P95 is the nearest rank, so it equals the maximum in clips 1, 2 and 4.

**The sampling phase matters.** The [earlier audit](performance-build113.md) caught a 49th line in clip 1 on a single frame. This new 8 Hz grid missed the entire line between samples. Neither build had any pixels of it to recognize. We also replayed clip 1 in full on both builds with just slot 154 replaced by a nearby frame that does contain the line. Results for that control are separate below.

## Time to speech

Times in milliseconds from the first visible sample to scheduling the first audio buffer. The player ran at zero volume. These values exclude console transport, live screen sampling, the output device and acoustic onset. Each stage has its own distribution. Adding the individual percentiles does not give the percentile of the total.

| Stage, P50 / P95 / maximum | 113 live | 114 live | 113 cache | 114 cache |
| --- | ---: | ---: | ---: | ---: |
| Processing one crop | 37.4 / 78.6 / 252.1 | 36.1 / 77.3 / 171.2 | 35.4 / 79.1 / 188.5 | 35.8 / 68.0 / 122.8 |
| Onset to confirmation | 169.2 / 282.3 / 408.2 | 83.4 / 224.9 / 407.1 | 165.4 / 300.4 / 415.9 | 87.3 / 195.1 / 411.1 |
| Enqueue | 0.5 / 0.9 / 4.7 | 0.5 / 0.8 / 3.9 | 0.5 / 0.6 / 0.8 | 0.5 / 0.6 / 0.9 |
| Waiting in queue | 1.2 / 458.0 / 1438.2 | 1.2 / 405.1 / 1379.0 | 1.3 / 457.1 / 1331.1 | 1.2 / 363.2 / 1304.5 |
| Request to first PCM | 26.3 / 60.8 / 73.4 | 26.0 / 55.3 / 162.1 | 1.0 / 1.8 / 4.5 | 1.1 / 4.6 / 4.7 |
| PCM to scheduling | 5.7 / 10.3 / 104.4 | 5.6 / 10.0 / 82.1 | 4.9 / 10.3 / 10.6 | 5.5 / 10.0 / 10.4 |
| **Onset to scheduling** | 214.8 / 682.1 / 1628.8 | 141.8 / 541.0 / 1584.5 | 176.9 / 633.3 / 1517.3 | 101.1 / 465.3 / 1483.5 |

On live playback, 40 of 47 matched lines started sooner. The median of the paired changes was a 97.5 ms reduction. Six starts took over 500 ms on 113 and four on 114. In 34 cases the new gate confirmed dialogue on the first visible slot. The previous gate always waited for another sample. The largest regression was Bert's last reply in clip 3, from 201 to 412 ms. Confirmation took 246 ms there and the first PCM took 162 ms. The biggest remaining wait was the second line of clip 1. The preceding recording was still playing when that line appeared. Time queued fell from 1,438 to 1,379 ms. The next overlapping line in the same scene waited 250 ms instead of 445 ms.

[Recognition](../../Sources/SubtitleCapture.swift) now uses the remaining frame budget to check new, centered, punctuated dialogue on an image with adjusted contrast. If the two high-confidence readings agree, [the gate](../../Sources/SubtitleGate.swift) can confirm eligible dialogue immediately. The second pass cannot establish a language switch or override the checks for a short unsigned word, a highlighted objective or two different speakers on the same frame. See [the precise conditions](../remote-play-ocr.md#how-recognition-works). These two readings share pixels and can share errors.

[Queue pacing](../../Sources/SubtitleQueue.swift) now starts responding at a projected wait of 450 ms, up to 50% above the base rate for a single queued reply. The Game monitor checks at 50 ms intervals while active. The maximum speed, crowd priority, replay behavior and Movie pacing are unchanged. A long first recording can still hold the second line. The player waits for its final buffer's playback callback.

## What changed on screen

- **Menu over dialogue, clip 2.** The visible `R1` button was centered at about 30% of the crop width. It was close to both the clipped color label and Joey's second row. [Text selection](../../Sources/SubtitleTextSelector.swift) now filters the button and its uppercase menu label before choosing a text column. The original 1010 × 120 crop retained both of Joey's replies. The first reply's live queue wait fell from 316 ms to 2 ms. Vision calls on these 200 live samples fell from 339 to 183, including the new confirmation checks. The menu consumed six playback starts on 113 and none on 114.
- **Language, clip 1.** The same pixels still read as Latin `Bce!`. The Russian dialogue context now gives the comparison and speech paths «Все!» while preserving the raw caption. The live voice changed from `en_0` to `aidar`. A gate test alternates Latin and Cyrillic readings without a second admission. It also checks an actual English reply and a subsequent English context.
- **One visible frame, clip 1.** For the separate `oneFull` control we used the frame bracketed by source times 746.134–746.167 s in place of the blank sample centered at 746.252 s, retaining the same 125 ms playback clock. The text was «Ну все, ну все! Угомонись, сука.» Vision returned the line on both builds. Build 113 left it unconfirmed, completing 13/14. Build 114 confirmed it in 96 ms, scheduled it after 349 ms and finished all 14. There is a cost to preserving speech. The next interjection, «Уф... Уф!», appeared just 250 ms later. Its latency rose from 215 to 2,019 ms, including 1,788 ms queued behind the recovered line. Both recordings finished. Neither the gain nor this extra wait is in the 47-line headline comparison.
- **Continuous speech.** Two expanding captions in clip 1 each have a second row with the same occurrence ID. In each case only the newly visible words played. The counts below treat each audible addition as a distinct line. The 35 named replies in the four clips use the assigned voices. The only change to the ordered pairs of dialogue text and voice in either pass was the corrected «Все!».

### Brief loss of recognition

We replayed clip 3 slots 24–61 with Mandy's single caption. For the interruptions, slots beginning at 46 were replaced with blank game frames beginning at 30. The 8-frame case exercises the boundary where the same text is allowed again. These interruptions are controlled substitutions. No such dialogue repeat occurred in the uninterrupted clips.

| Fresh blank readings | Duration | Completed starts on 113 | Completed starts on 114 |
| ---: | ---: | ---: | ---: |
| 0 | 0 ms | 1 | 1 |
| 4 | 500 ms | 1 | 1 |
| 5 | 625 ms | 2 | 1 |
| 8 | 1,000 ms | 2 | 2 |

At 8 Hz, Game mode with Remote Play enabled now keeps the row until eight fresh misses. Skipped observations do not advance the count. A different confirmed line or speaker can still replace it immediately. Two identical replies from the same speaker separated by less than one second without other dialogue can be merged. A recognizer cannot infer the speaker's intent from empty frames alone.

## Throughput, CPU and memory

| Pass | Processed / 1,288 | Vision calls | Reused readings | CPU | Mean / peak / final footprint, MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| 113 live | 1287 | 1462 | 169 | 20.4% | 909.4 / 1035.0 / 854.0 |
| 114 live | 1288 | 1371 | 170 | 19.2% | 940.0 / 1072.3 / 860.4 |
| 113 cache | 1287 | 1455 | 169 | 18.9% | 49.2 / 103.0 / 44.4 |
| 114 cache | 1288 | 1372 | 170 | 16.6% | 53.9 / 115.9 / 48.6 |

**The live memory peak increased by 37 MiB (3.6%).** At the peak on 113, Silero accounted for 935.5 MiB, OCR for 84.3 MiB and the reader for 15.3 MiB. At the peak on 114 they used 947.8, 105.5 and 19.1 MiB. The runs had different compiler and memory histories, so a single pair cannot isolate the cost of the code changes. The cache passes required no new speech worker. Their peaks were 103.0 and 115.9 MiB. In the last second of a four-second post-stop observation the reader alone averaged 14.5 and 15.4 MiB. Cache playback saves this much memory only when the worker has actually unloaded.

The 113 driver skipped slot 74 in clip 3 on the live pass and slot 20 in clip 2 on the cache pass. Neither was a dialogue onset. Build 114 processed every slot in both passes. The number of samples finishing more than 125 ms after their scheduled time fell from 22 to 6 live and from 12 to 1 with cached speech. The extra pass for fast confirmations increased the clip 3 live request count from 558 to 602. The menu savings more than offset this on these four clips.

### Five additional OCR readers

With five background readers, **both builds finished the same 28 lines with the same voices in order**. Build 114 started 25 of them sooner. Three lines still took over 500 ms in each run. The faster confirmations cost more OCR work in this scene. Three samples ran over the 125 ms budget on build 114, but no slots were skipped.

| Clip 3, 82 seconds, live synthesis | 113 | 114 |
| --- | ---: | ---: |
| Slots processed / Vision requests | 656 / 565 | 656 / 598 |
| Crop P50 / P95 / max, ms | 50.7 / 70.5 / 115.4 | 53.7 / 97.6 / 145.0 |
| Confirmation P50 / P95 / max, ms | 181.4 / 195.5 / 196.7 | 112.3 / 190.3 / 193.1 |
| Onset to scheduling P50 / P95 / max, ms | 225.0 / 680.9 / 728.3 | 165.8 / 623.4 / 638.7 |
| CPU of the measured reader and its helpers | 13.5% | 15.5% |
| Mean / peak / final footprint, MiB | 969.8 / 1102.3 / 800.0 | 897.8 / 1015.5 / 856.1 |

Each background process replayed the same scene as fast as possible, completed once and restarted. Both tests used the same reference replay executable with the OCR helper of the build being measured. The foreground process ran at 8 Hz after a separate serial warmup of Vision. Its OCR preparation took 119 and 132 ms. A live window test was also running during part of the build 114 test. Most of the peak difference came from Silero. Its footprint at the combined peak was 1,012.1 and 958.6 MiB. The direction of the peak change differed from the four-clip run.

An earlier attempt ran build 114 with five build 113 helpers during cold initialization. The first request reached the 60-second timeout before the first scene began. The background readers also failed. We could not establish the cause. We warmed Vision sequentially before repeating the test with matching helpers. The first preparatory launch on 114 took 13.41 seconds and the second took 128 ms. These completed runs measure contention during recognition and playback. They do not demonstrate reliable simultaneous cold starts.

## First OCR request

**The first launch can still take tens of seconds.** The main 113 run prepared OCR in 353 ms, with both OCR and speech ready at 3.82 s. The completed 114 run waited 27.53 s for Vision. The new early check allowed this work to finish. Startup is outside the per-line distributions. The large spread between launches prevents attributing the difference to the build alone.

A first 114 attempt prepared OCR in 143 ms and both components in 4.49 s. It stopped at clip 3 slot 419 when Vision returned `TextRecognition.CRImageReaderError error 1` even after its in-process retry. Another test was initializing the packaged helper at that time. The cause is unknown. This replay driver propagates an unrecovered error. Live capture has a separate recovery loop for this case. We discarded the interrupted run and replayed all four clips from the start. No scene results from different attempts were combined.

Separate cold-start tests located one source of the delay. [Helper timing](../../OCR/ReaderOCR.swift) placed the first crop at 0 ms and the start of the first Vision request at 8–9 ms. Samples taken inside test helpers showed Vision creating its text detector, Espresso validating a model and the Neural Engine client awaiting compilation. In one test the helper had accumulated 1.94 seconds of CPU time, then waited on the service. A successful cold run using the original timeout took 59.01 seconds. Two more fresh processes took 160 and 141 ms. A trial that requested CPU processing timed out once and then took 15.69 s. Only accurate revision 3 reported support for both recognition languages on this Mac.

A fixed four-second timeout interrupted genuine compilation. We discarded that approach. [The startup check](../../Sources/OCRWorker.swift) now uses the first write and cumulative helper CPU time at four seconds. It terminates a blocked first write or a helper that has consumed less than 100 ms of CPU. Greater CPU use or an unavailable counter retains the normal 60-second first request deadline. The warm deadline stays at five seconds. A stall after substantial CPU work can still last until the long deadline. We cannot guarantee a short first launch following system cache changes.

The [recovery tests](../../Tests/Integration/check-ocr-startup.sh) released the blocked writer in 4.28 s and the helper sleeping after consuming the frame in 4.27 s. A replacement prepared successfully in each case. An explicit cancellation returned in 0.26 s. A synthetic worker that spent 250 ms of CPU and waited five seconds before replying survived the check. Three fresh optimized build 114 helpers prepared successfully in 258, 139 and 148 ms after compilation.

## Method and checks

- The [original audit](performance-build113.md#test-method-and-limits) used temporary frames. For this comparison we captured fresh, muted 1080p playback of the same four YouTube sources with YouTube captions off. We sampled the in-game subtitles at (358, 790) in a 1726 × 971 rendering. The nearest midpoint of the browser's before/after frame times was within 50 ms of each grid time. There are 256, 200, 656 and 176 distinct slots. We checked the onset pairs visually. The four arrays of crops were held fixed for both versions, outside the repository.
- The optimized 113 module came from `main` at `9be92ae` before editing. The 114 module came from the local sources. A temporary harness combined [the replay decoder](../../Tests/RemotePlay/Replay.swift) with [the isolated speech fixture](../../Tests/Integration/VoiceScenePlayback.swift). Both versions had the same timing probes at scheduling, completion and expiry. A monotonic clock drove the samples at 8 Hz. A slot more than one interval late was skipped. The reader received visibility changes, confirmed lines and corrections. Each scene drained before the next, with fresh recognition history and a fresh gate. Timing runs can include background build and test activity. Small differences in CPU, memory or individual starts should be treated as run variation.
- We used Game mode, Remote Play OCR, cast priority, base speed 1.12× and local Silero with no bundled dialogue catalogue. Aidar read Jason, Brian and unsigned Russian lines. Kseniya read Mandy. Eugene read Bert, Cal and Joey. Live playback began with a prewarmed worker and empty audio cache. The second pass used the resulting files after invoking the critical memory handler to unload the worker. This simulates the app response without inducing actual system memory pressure.
- We matched frame events to playback requests by observation time and occurrence ID, then checked ordered text and IDs through the final completion callbacks. The [CSV](performance-build114-events.csv) uses per-scene local IDs, zero-based slots and one-based line numbers. The main runs are `before` and `after`. The `controlsOld` and `controlsNew` runs contain the single-frame and interruption tests. The `loadOld` and `loadNew` runs use the same contention setup. Filter by run and pass, then use the nonempty totals for the timing comparison. Menu rows have no dialogue onset. The opening line already on screen has no total.
- We sampled macOS physical footprint at about 100 ms intervals using the same `proc_pid_rusage` fields as [the worker benchmark](../../Tools/voice-benchmark/footprint.c). Simultaneous samples include the test reader, ReaderOCR and the speech worker when present. CPU is process CPU time divided by wall time, with a fully occupied logical core at 100%. Browser, desktop UI, system services and load generators are excluded. The peaks can miss short allocations. These tests cannot establish long-session leak rates.
- Both languages completed 5/5 Station lines and 8/8 Junction lines with live and cached playback. Market kept all its cast lines, with lower-priority crowd omissions. The isolated test verified the full duration and completion of all 23 cached lines per language after unloading the speech worker. No new worker launched. These are [separate voice fixtures](../../Tests/Integration/VoiceScenePlayback.swift), excluded from the gameplay totals.
- The optimized replay tool and its v1.4.0 control compiled. With the OCR helper copied from the packaged app, the separate single-frame fixture passed in 67 ms. The DMG checksum and deep strict code signature checks passed. Version 1.7.3 and build 114 came from the mounted app and matched the local copy.
- The Swift checks and 30 Python tests passed. After a screen lock interrupted the UI checks, we reran the voice picker and live region tests separately on the unlocked desktop. Both languages passed voice selection and persistence, live capture, redraw, menu exclusion, speaker changes and a short reply. After deliberately suspending the active OCR helper, [the window test](../../Tests/Integration/Live/RegionPreview.swift) verified that its replacement read and played the next live subtitle in each language.
