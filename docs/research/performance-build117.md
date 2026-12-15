# Startup, overlapping dialogue and memory on builds 114 and 117

December 15, 2026 · Subtitle Reader 1.7.3 · Apple M5 Pro, 48 GiB · macOS 27.2.1

[Per-line timings](performance-build117-events.csv) · [Cycle measurements](performance-build117-cycles.csv) · [Memory series](performance-build117-memory.csv) · [Startup trials](performance-build117-startup.csv) · [Heap and leak checks](performance-build117-retained.csv) · [Previous comparison](performance-build114.md)

**Build 117 finished 392/392 expected lines. Build 114 finished 391/392.** We replayed the same four gameplay excerpts eight times per build. All common lines matched in text, voice assignment and playback order. Neither build repeated a line, read a menu or expired a queued reply. There were 383 paired start times. Among the 79 overlapping replies with times on both builds, **66 started sooner on 117**. Their mean changed from 634.9 to 592.9 ms. The main gains came from the two longest waits. Releasing temporary voice buffers after each pipe read eliminated 25.95 MiB of retained data by the last synthesis cycle.

## Overlapping dialogue

We chose the overlap group from [the previous build 114 measurements](performance-build114-events.csv). It contains the ten distinct dialogue lines that spent more than 100 ms in the live queue in that dataset. For clip 1 the source is the `controlsNew` run of `oneFull` with the short line included (lines 2, 6, 10 and 11). The remaining lines are 4, 11, 12, 22, 23 and 24 in clip 3. We kept these same lines in all cycles regardless of the actual wait in this test. The ten lines repeated eight times give 80 expected starts per build. The first table includes every pair with known onsets and playback on both builds.

| Measure | Paired lines | 114 P50 / P95 / max, ms | 117 P50 / P95 / max, ms | Faster on 117 |
| --- | ---: | ---: | ---: | ---: |
| All timed lines | 383 | 135.2 / 630.1 / 2008.8 | 128.1 / 603.4 / 1804.9 | 245 |
| Live synthesis | 192 | 144.6 / 680.2 / 2008.8 | 144.6 / 609.5 / 1747.9 | 125 |
| Generated audio from cache | 191 | 114.2 / 577.0 / 1918.3 | 105.2 / 562.0 / 1804.9 | 120 |
| Overlapping lines | 79 | 462.5 / 1971.4 / 2008.8 | 459.8 / 1728.0 / 1804.9 | 66 |
| Only queue wait on those lines | 79 | 315.5 / 1741.7 / 1788.8 | 298.6 / 1511.9 / 1550.8 | 64 |
| Other lines | 304 | 118.4 / 248.5 / 524.8 | 111.4 / 252.2 / 477.9 | 179 |
| Overlaps in scenes with identical playback | 76 | 459.3 / 1971.4 / 2008.8 | 450.0 / 1725.9 / 1747.9 | 64 |
| Only queue wait in that subset | 76 | 289.4 / 1741.7 / 1788.8 | 275.2 / 1509.6 / 1527.7 | 62 |

The clock starts on the first sampled game frame containing the line. It stops when the player schedules the first audio buffer. This includes recognition, confirmation, queueing, synthesis or cache lookup and scheduling. It excludes console transport, the interval before the first captured sample and the audio output device. The player volume was set to zero. Completion uses the player's final playback callback. We did not measure acoustic onset or judge intelligibility at maximum speed.

[Game pacing](../../Sources/SubtitleQueue.swift) now responds when the projected wait for the first eligible reply exceeds 400 ms, down from 450 ms. It can apply the same 75% increase as a longer burst, with a faster upward ramp. At the default 1.12× that means up to 1.96×, previously 1.68× for one queued line. The absolute cap remains 2×. The reader still waits for completion and does not cut the current recording, mix voices together or accelerate the foreground solely for a waiting crowd line. Movie mode is unchanged.

Build 114 missed line 10 of clip 1 in cycle 2. The next line then had less audio ahead of it on 114. Its start time changed from 209.1 to 1,804.9 ms in that cycle. We kept that pair in the main comparison. For the last two rows we excluded the entire affected scene from both builds. This leaves 76 overlapping replies from scenes with identical playback. Their mean start time changed from 630.0 to 567.6 ms. Mean queue wait changed from 487.1 to 431.8 ms. These are the same excerpts under a narrower comparison.

In the opening exchange, the second line improved from 1,527.3 to 1,330.2 ms at the median. The interjection after the one-frame line improved from 1,944.9 to 1,727.0 ms. Across all matched starts, 36 and 32 took over 500 ms on 114 and 117 respectively. The median of paired differences on overlaps was a 25.6 ms reduction. The difference between two separately calculated medians is smaller here.

| Clip and line | Median start on 114, ms | Median start on 117, ms | Faster on 117 |
| --- | ---: | ---: | ---: |
| 1 · 2 | 1,527.3 | 1,330.2 | 8/8 |
| 1 · 6 | 440.6 | 442.0 | 6/8 |
| 1 · 10 | 322.7 | 322.5 | 4/7 |
| 1 · 11 | 1,944.9 | 1,727.0 | 7/8 |
| 3 · 4 | 204.6 | 187.3 | 6/8 |
| 3 · 11 | 600.0 | 585.8 | 7/8 |
| 3 · 12 | 195.0 | 142.5 | 8/8 |
| 3 · 22 | 516.9 | 504.3 | 7/8 |
| 3 · 23 | 184.6 | 161.3 | 5/8 |
| 3 · 24 | 574.3 | 540.3 | 8/8 |

## The one-frame reply under load

During the first eight-cycle comparison, 114 finished 392/392 lines. Intermediate build 115 finished 391/392. In cycle 6 of clip 1, the reader recognized line 10 at slot 154 in about 128 ms. The ordinary retry budget estimates the cost of a second pass from the first and aims to finish both in 125 ms. The text disappeared before the next sample. Nothing reached the queue for that line.

Build 116 introduced the fix carried over to 117. It gives a new, centered, single-row line without a speaker name one more opportunity to start its contrast check. This applies in Game mode with Remote Play enabled. It requires a known direction, high confidence, an uppercase start, sentence punctuation, at least 18 characters and three words. There must have been just one pass. At 8 Hz the check can start up to **156.25 ms** from the start of recognition, provided a pending frame is no more than 156.25 ms newer. The second call can finish later and delay the next sample. The existing agreement and language checks still apply. [Boundary tests](../../Tests/RemotePlayFramesTests.swift) cover the time and pending-frame limits.

A second eight-cycle comparison gave 391/392 on 114 and 392/392 on 116. Build 114 missed the same one-frame line in cycle 6. The only subsequent app change was to drain temporary voice buffers.

During cycle 2 of the final run, 114 read the same text on the first pass in 112.6 ms including frame decoding and gate work. The projected second pass did not fit the ordinary budget. On 117, two passes and the gate finished in 159.8 ms. Only 117 played the line. Individual Vision timings vary, so we also isolated the decision with controlled delays.

For a controlled reproduction we put the real frame between two empty readings after establishing the language. A local pipe proxy held each matching OCR response for at least 128 ms including recognition. All three tested builds got the raw text right ten times. The gate admitted it **0/10 on 115, 10/10 on 116 and 10/10 on 117**. At 180 ms all three stopped after one pass and admitted 0/3. These are deliberate delays. A subtitle that falls entirely between samples is still invisible to the reader.

## OCR startup

[Reader](../../Sources/SubtitleReader.swift) can start Vision preparation before loading a catalogue or finishing voice discovery. The [synthetic bilingual crop](../../Sources/SubtitleCapture.swift) is limited to 960 × 128. Capture and preview keep the original pixels. The [preview](../../Sources/RegionPreviewCoordinator.swift) waits for existing preparation and can transfer an idle, initialized [OCR worker](../../Sources/OCRWorker.swift) on redraw or Enter. The old owner closes permanently. Only the process and its pipes transfer. A busy worker is closed and the next capture can start fresh. Stop and cancel still release the active capture.

Ten pairs per sequence used fresh harnesses and fresh OCR processes on a Mac with **warm system caches**. We alternated which build went first in each pair during cycle 2, with four concurrent replay processes. All 100 trials read the same opening Russian subtitle from a 1010 × 120 frame. Width and height below describe the area requested for synthetic preparation. The clock starts after the harness loads and decodes the frame. It includes launching the OCR helper. “Live” starts at the transition to capture and ends on the first recognized result. It excludes the user's selection time, ScreenCaptureKit, the dialogue gate and speech.

| Sequence | Preparation, ms | Preview, ms | Live, ms | Total, ms | Worst total, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Direct 1010 × 120 | 231.1 → 261.4 | — | 109.9 → 109.5 | 346.8 → 336.3 | 475.6 → 574.1 |
| Direct 1920 × 320 | 227.5 → 227.5 | — | 106.5 → 100.3 | 337.2 → 315.9 | 461.2 → 459.3 |
| Direct 3600 × 400 | 230.0 → 225.1 | — | 97.1 → 96.5 | 309.1 → 312.0 | 408.2 → 406.5 |
| Manual preview without preparation | — | 215.9 → 233.3 | 350.3 → 97.1 | 559.7 → 348.4 | 795.5 → 433.2 |
| Prepared preview | 217.6 → 216.9 | 216.4 → 139.2 | 104.1 → 97.9 | 557.6 → 480.2 | 752.2 → 533.7 |

Arrows show 114 → 117. Each column except the last gives a median. With ten observations the nearest-rank P95 equals the maximum. In the manual test, 114 launched and prepared a second helper after preview. In the prepared test, 114 used a separate preview helper and reserved the prepared one for live capture. Build 117 used one process throughout both sequences. Reuse saved 253.2 ms at the manual transition (72%). Direct starts varied. At 1010 × 120, median preparation rose by 30.3 ms under load even as the median total fell by 10.5 ms. There is no consistent speedup from resizing the synthetic image alone. These trials also exclude any benefit from overlapping preparation with catalogue loading.

### After the other readers exited

We repeated all 100 trials after both pairs of replays ended. All returned the expected text. System caches were still warm. Medians and maxima below use the same definitions.

| Sequence | Preparation, ms | Preview, ms | Live, ms | Total, ms | Worst total, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Direct 1010 × 120 | 139.4 → 134.5 | — | 90.1 → 88.4 | 229.4 → 223.5 | 291.2 → 260.5 |
| Direct 1920 × 320 | 133.5 → 134.2 | — | 89.3 → 88.3 | 222.2 → 224.8 | 248.1 → 258.9 |
| Direct 3600 × 400 | 134.7 → 135.5 | — | 90.7 → 91.8 | 224.9 → 227.3 | 246.7 → 247.8 |
| Manual preview without preparation | — | 137.4 → 136.1 | 228.9 → 89.4 | 372.0 → 225.7 | 430.3 → 302.7 |
| Prepared preview | 139.5 → 129.4 | 134.7 → 88.0 | 87.5 → 76.9 | 361.9 → 294.2 | 383.4 → 328.1 |

### First use of the system model

**System compilation remains a separate risk.** Before the paired run, the first 114 preparation took 27.17 s. Four fresh helpers then took 121–128 ms. The earlier [114 audit](performance-build114.md#first-ocr-request) also observed the Neural Engine compiler waiting for tens of seconds. There is no controlled way in these tests to restore the same cold system cache for both builds. We did not clear macOS caches. The first-request deadline remains 60 s, with an early four-second check for no progress. The warm deadline remains five seconds.

**Discarded pilot.** A temporary prototype tried a second Vision request on the GPU if the primary helper was still initializing. A standalone GPU request prepared in 338 ms after the first successful default run. When tried concurrently during a cold launch, neither process finished in time. The prototype reported failure after 64 s. A separate build 114 reader in progress saw a Vision error at the end of clip 3 and missed most of clip 4 and the following clip 1 during recovery. We stopped the competing startup experiment. We removed the parallel path and reran both builds from the beginning with serial preflight. Only the final preflight and paired run contribute to the main tables. This timing association does not establish the cause of the Vision error.

## Sustained load and memory

| Per build, excluding preparation and rest | 114 | 117 |
| --- | ---: | ---: |
| Time in scenes including drain, s | 1,296.6 | 1,296.2 |
| Processed frames | 10,303 | 10,301 |
| Skipped slots | 1 | 3 |
| Vision requests | 11,051 | 11,050 |
| Errors returned to the driver | 0 | 0 |
| Frames finishing over 125 ms late | 60 | 62 |
| Samples of process memory | 12,130 | 12,129 |
| CPU, one logical core at 100% | 18.2% | 17.9% |
| Mean footprint, MiB | 751.8 | 742.6 |
| Peak footprint, MiB | 1,076.8 | 1,063.4 |
| Reader / OCR / Silero at that peak, MiB | 18.7 / 75.5 / 982.6 | 15.2 / 58.1 / 990.1 |
| Final cache-only cycle peak, MiB | 112.2 | 97.1 |

Each session covered 21 minutes 28 seconds of source time. Including queue drain and pauses, the first through last cycle took 22 minutes 20 seconds per build. The frame driver received 10,304 scheduled slots per build. The driver drops samples more than 125 ms behind schedule. All four skipped slots across both builds occurred in cycle 2 with concurrent startup trials. The two additional skips on 117 did not cost a dialogue event.

We sampled macOS physical footprint about every 100 ms using proc_pid_rusage. Each sample sums the reader harness, its own OCR helper and any Silero process at that instant. We sampled resident size separately. The cycle table gives the components **at the combined peak** and their mean over the cycle. Rest samples average the interval from 3 to 5.5 seconds after the last playback drained. CPU sums process user and system time relative to wall time with one logical core at 100%. The browser, other readers, system services and the full application UI are outside the totals. Very short peaks can fall between samples.

The [memory series](performance-build117-memory.csv) uses non-overlapping ten-second windows from the first cycle through shutdown. The last window can be shorter. Both builds used one Silero process through cycle 7. It remained resident even when playing cached audio. At the start of cycle 8 the test explicitly triggered critical pressure handling. All 49 cached lines then finished on each build without relaunching Silero. In the earlier 114 versus 115 run both first Silero processes exited during cycle 2. Each was later replaced once. That cycle completed from cache and the cause of the simultaneous exits was not logged.

### Temporary voice data

The comparison of builds 114 and 116 exposed a problem that disappeared on teardown. The player held 416 buffers of 16 KiB each after one synthesis cycle on build 116. After the next synthesis cycle there were 831. Cache playback left the count unchanged. A reference tree pointed to a thread's autorelease pool. The long-lived dispatch block that reads the worker's stdout kept the temporary Foundation objects until the pipe closed.

[Build 117 drains the pool after each read](../../Sources/VoiceProcess.swift). The decoder keeps its own partial JSON across reads. Delivery still waits for the consumer to acknowledge each PCM packet. The [regression test](../../Tests/VoiceWorkerLifetimeTests.swift) streams 512 responses carrying 12 MiB of PCM through a real pipe, checks the decoded byte count and queries live allocator usage before the worker exits. The same test measured 17,490,672 additional bytes on 114 and 116 versus 623,248 on 117 in each of three runs per build. The old versions failed the 6 MiB guard. This measures bytes in use by the test process, a different quantity from the sampled physical footprint.

| After cycle | 114 Foundation buffer storage, MiB | 117 Foundation buffer storage, MiB | 114 reader at rest, MiB | 117 reader at rest, MiB |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 6.50 | 0.00 | 19.28 | 15.66 |
| 2 | 6.50 | 0.00 | 20.06 | 13.60 |
| 3 | 12.98 | 0.00 | 26.18 | 13.57 |
| 4 | 12.98 | 0.00 | 26.16 | 13.56 |
| 5 | 19.47 | 0.00 | 34.40 | 14.03 |
| 6 | 19.47 | 0.00 | 33.18 | 15.97 |
| 7 | 25.95 | 0.00 | 40.26 | 15.22 |
| 8 | 0.00 | 0.00 | 15.13 | 16.27 |

The [heap snapshots](performance-build117-retained.csv) count the reader's **NSConcreteData (Bytes Storage)** allocations separately from the data objects themselves. On build 114 the fourth live synthesis cycle left 1,661 of these buffers until the speech worker unloaded. On 117 none remained at any of the eight rest points. Overall memory still depends heavily on Silero. This comparison does not establish a reduction in the voice model's memory requirement.

### Leak checks and remaining retention

- We sampled the reader, OCR helper and resident Silero worker with `leaks --noContent --forkCorpse` after cycles 1, 4, 7 and 8. The last cycle had no speech process. All OCR and Silero scans reported zero leaks. Both readers showed 31 listener allocations (1,984 bytes) while the audio graph existed. The same addresses remained at all four checks within each process. After the reader and player were released, both scans reported **zero leaked blocks**. In the CSV an empty cell means that the corresponding check was not run.
- To isolate the audio graph, two separate controls with stack logging on the unchanged player code showed 42 blocks (2,912 bytes) immediately after setup. The stacks included AudioToolbox's AUListenerAddParameter. The count did not change after 1,500 background switches. It fell to zero after releasing the player each time.
- During actual replay, the reader, voice, capture and worker objects all cleared their weak references. The process sampler saw no OCR or speech child after Stop. To make this visible, the driver requested full shutdown with `prepareForNextStart: false`. The normal UI can prepare a new helper for the next session.
- **Reachable memory inside Apple Neural Engine grew during OCR.** On 117 the OCR heap went from 1,404 NSUUID objects after cycle 1 to 11,057 after cycle 8 (345.5 KiB for the objects alone). Build 114 ended at 11,058. The growth was close to one 32-byte object per Vision pass, plus storage for the collection. A reference tree from the identical helper used with 116 traced hundreds of these objects to the shared Apple Neural Engine client. The count of Vision recognition requests resident at the end was 2 on 117. The helper exits with the session. We did not force periodic restarts because the system's cold initialization can interrupt capture. These results cannot rule out slower growth over multiple hours.

## Test design

- We used the same four intervals as the [114 comparison](performance-build114.md). We sampled in-game text from muted 1080p YouTube playback, with YouTube captions off. The browser rendered 1726 × 971. The strip at (358, 790) measured 1010 × 120. The first cut of clip 3 stopped early, so we took overlapping samples beginning at 1002 and 1039 seconds. Every slot uses a distinct source capture. We held the files fixed for all repetitions of both builds.

| Interval | Samples per cycle | Dialogue lines |
| --- | ---: | ---: |
| [1 · 12:07–12:39](https://www.youtube.com/watch?v=uWcy5yQ9wvc&t=727s) | 256 | 14 |
| [2 · 44:10–44:35](https://www.youtube.com/watch?v=HGc7_joO3J0&t=2650s) | 200 | 2 |
| [3 · 16:04–17:26](https://www.youtube.com/watch?v=xzBwLrp3IJI&t=964s) | 656 | 28 |
| [4 · 12:17–12:39](https://www.youtube.com/watch?v=s0Q0mG750yU&t=737s) | 176 | 5 |
| **Total** | **1,288** | **49** |

- We selected the nearest midpoint between player times before and after each screenshot, within 59 ms of the 8 Hz grid except for one deliberate change. Slot 154 in clip 1 uses a source frame bracketed by 746.129–746.178 s to include the brief line seen in the earlier audit. That frame appears at 746.250 s on the replay grid, 250 ms before the next interjection. It is a controlled stress case. Natural sampling can still miss it. Clip 1 opens mid-line, so the first line counts toward coverage but is excluded from latency. We checked the new onset slots against the recognition changes and inspected ambiguous frame boundaries. A continuing subtitle can have two spoken additions sharing one occurrence ID.
- The optimized test modules used a snapshot of local build 114 and the 117 sources with identical test-only timing probes. The 114 and 117 packaged OCR executables had the same SHA-256. The temporary harness used [the replay decoder](../../Tests/RemotePlay/Replay.swift), the actual recognition and gate paths, and the isolated reader, Silero runtime and audio setup from [the voice integration test](../../Tests/Integration/VoiceScenePlayback.swift). It delivered visibility changes, corrections and admitted lines to Reader.receive. Each scene drained before resetting recognition history and the gate. The same reader, player, library and capture objects stayed alive across cycles. The replay driver skips frames more than 125 ms late and logs recognition errors. It does not reproduce the live stream's retry backoff.
- Each build had its own temporary profile, files and processes. Both ran at 8 Hz on the same Mac with a staggered start after serial preparation. The previous 114 and 116 runs were still active during the first four cycles and for the opening seconds of cycle 5. The startup trials, compilation and other regression tests also created load. This is a shared-machine stress run with variable contention. Small differences are descriptive. The eight cycles repeat the same material and are not independent gameplay samples.
- We enabled Game mode, Remote Play recognition and cast priority. The base rate was 1.12×. Aidar read Jason, Brian and unsigned dialogue. Kseniya read Mandy. Eugene read Bert, Joey and Cal. No dubbed catalogue was installed. Odd cycles started with empty test audio folders. Even cycles reused their generated files. The harness requested a prewarmed voice at the start of each scene and every 20 seconds until the final cycle. Before cycle 8 we invoked the app's critical pressure handler to unload the voice worker. This tests the handler without imposing system memory pressure. The source crops and spoken text remain outside the repository.
- In the event CSV, slots start at zero and lines at one. Occurrence numbers are local to each scene. Enqueue time already includes OCR and confirmation. The total adds queue, first PCM and scheduling times. The completion column is measured from the same onset. Medians use midpoint interpolation for even counts. P95 uses nearest rank. Stage percentiles cannot be added to recover total latency.

## Verification

- All 26 Swift test suites and nine of the 13 integration programs ran and passed on 117, including the bilingual window selector. We compiled the same testable module and fixtures as [the integration runner](../../Tests/Integration/check-dialogue-library.sh) and used the signed ReaderOCR from the app. All 30 Python tests passed. CharacterRosterUI, DialogueLibraryUI, PackVoicePickerUI and RegionPreview passed on 115. The library check needed a separate run. The desktop locked before the next full window check. The first three controls were inaccessible on 116 and the live test was deferred. The desktop remained locked during the final run, so these four checks are unverified on 117.
- On 115, [live window tests](../../Tests/Integration/Live/RegionPreview.swift) verified identical OCR PIDs before and after Enter on a quiescent preview in English and Russian. They also covered redraw, Escape, audio import and replacement, exclusion of the controller menu, speaker changes and a short reply. When the test suspended the active helper, live capture replaced it and the next line played in both languages.
- [Worker tests](../../Tests/OCRRecoveryTests.swift) verified one-time transfer, isolation from late preview frames, recovery after a stall, retries after Vision errors, a slow active startup, a blocked first write and a blocked read. The two stalled preparations returned in 4.27 s each. Explicit cancellation took 0.28 s. The [overlap check](../../Tests/SubtitleQueueTests.swift) failed on the original pace and passed on the new one.
- Separate [voice fixtures](../../Tests/Integration/VoiceScenePlayback.swift) completed 5/5 Station and 8/8 Junction lines on both audio paths in both languages. With cast priority enabled, Market completed 5/10 live and 6/10 from cache in Russian, and 5/10 on both paths in English. Every foreground line finished. The remaining lines were background dialogue. All 23 cached clips in each language completed individually under simulated critical pressure without another voice worker.
- [Lifecycle test](../../Tests/Integration/ReaderLifetime.swift) released 500/500 weak references per build across 100 create, receive and Stop cycles. The tracked objects were Reader, SubtitleVoice, DialogueStore, ProfileDialogueFiles and SubtitleCapture. This check used no active screen stream or external speech model.
- The local and mounted apps both reported 1.7.3 (117). The DMG checksum, deep strict signatures and recursive bundle comparison passed. DMG SHA-256 was `d0fa94503548e3a316a4570d50382814d7fe95cfe76a270bebfb5c2532dc84a1`. The local installer has not been published.
