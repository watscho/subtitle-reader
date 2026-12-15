# Worker lifetime during live dialogue on builds 117–119

December 15, 2026 · Subtitle Reader 1.7.3 · Apple M5 Pro, 48 GiB

[Intermediate comparison and startup measurements](performance-build118.md) · [Earlier buffer retention](performance-build117.md#temporary-voice-data)

**Build 119 completed all 2,205 expected lines in order with the intended voices and zero repeats.** Build 117 completed the same lines and scheduled 43 extra playbacks, all of the last line in clip 4. The new build started 405 of the 450 overlapping replies sooner. Their median delay fell from 421 to 385 ms. The longest waits still exceeded a second. Neither build showed a growing pile of audio buffers. The OCR helper retained about one small identifier per Vision call until it closed.

[All starts](performance-build119-events.csv) · [Cycle totals](performance-build119-cycles.csv) · [Memory and CPU](performance-build119-memory.csv) · [GPU](performance-build119-gpu.csv) · [Heap checks](performance-build119-retained.csv) · [Fresh OCR](performance-build119-startup.csv) · [Warning test](performance-build119-warning.csv)

## Sustained comparison

Both builds replayed [the four supplied video excerpts](performance-build118.md#test-design) in parallel on the same Mac, starting six seconds apart. Each reader processed 45 cycles of 161 seconds, or **2 h 00 min 45 s of source material per build**. Including warm-up, playback drains and five-second breaks, the sessions lasted about 2 h 06 min. The two processes used separate test libraries. The 22 odd cycles through 43 cleared generated speech before playback. The 22 even cycles kept it. Cycle 45 ran from cache after a simulated critical signal unloaded Silero. Each model launched once. The Mac reported normal system memory pressure throughout this final comparison. The earlier warning run and the controlled warning test are separate measurements.

| Outcome | 117 | 119 |
| --- | ---: | ---: |
| Correct, completed lines | 2,205 | 2,205 |
| Missing lines, wrong voices, expired queue entries | 0 | 0 |
| Extra completed playbacks | 43 | 0 |
| Total audio starts | 2,248 | 2,205 |
| Frames processed out of 57,960 | 57,948 | 57,939 |
| Skipped slots | 12 | 21 |
| Frames completed more than 125 ms after their slot | 159 | 222 |
| OCR errors | 0 | 0 |

We compared each scene's complete ordered sequence of words and voices against the first capture review, including the single-frame interjection. For 117 all 43 extra starts corresponded to «Кол» at slot 175 in clip 4. The other two cycles had only the correct reading. Build 119 skipped nine more frame slots overall. No expected words were lost. The four short excerpts recur throughout the test, so results do not describe the rest of these videos or other games.

### Time to the first audio buffer

The start time is the first 8 Hz sample containing the words. The end time is when the audio player schedules its first buffer. Volume was zero. This excludes console transport, output hardware, acoustic onset and up to one sampling interval before the visible frame. The first line in clip 1 was already on screen on entry, leaving 48 measurable lines per cycle. We excluded extra starts from timing pairs. P95 is the nearest rank. The overlap set was fixed before testing using the [same ten lines as before](performance-build117.md#overlapping-dialogue).

| Paired population | Pairs | 117 median / P95, ms | 119 median / P95, ms | Earlier on 119 |
| --- | ---: | ---: | ---: | ---: |
| All timed lines | 2,160 | 142.0 / 599.3 | 136.7 / 536.8 | 1,244 |
| Fresh synthesis, including prepared speech | 1,056 | 160.6 / 625.2 | 150.5 / 541.0 | 622 |
| Cache playback | 1,104 | 117.6 / 568.2 | 113.3 / 533.8 | 622 |
| Overlapping lines | 450 | 420.6 / 1,717.0 | 385.3 / 1,663.3 | 405 |
| Queue wait alone for overlaps | 450 | 250.3 / 1,512.3 | 239.1 / 1,462.9 | 382 |
| Other lines | 1,710 | 123.2 / 248.2 | 122.7 / 240.9 | 839 |
| Lines prepared early on 119 | 154 | 570.2 / 1,752.7 | 434.1 / 1,674.1 | 151 |
| Dequeue request to first PCM for those lines | 154 | 30.4 / 62.4 | 0.9 / 1.4 | 154 |

All 154 preparations finished before the playback request. They began a median 268 ms ahead of that request. The median paired reduction across all overlaps was 38.8 ms. Starts beyond 500 ms fell from 164 to 139. Both builds had 90 starts beyond one second. On clip 1, the median start of line 2 went from 1,326 to 1,276 ms and line 11 from 1,717 to 1,663 ms. On 119 the median queue wait alone for line 11 was 1,463 ms. Waiting for the preceding recording to finish dominates this case, even with its successor ready. Build 119 kept the existing playback cap and did not interrupt the preceding speech.

The goals of a median below 100 ms, overall P95 below 400 ms and overlap P95 below one second remain open. No listening test assessed intelligibility at the highest rate. A live PS Remote Play game was unavailable. The sustained test used captured frames through the production recognition, speaker, queue and playback code. The separate window fixture exercised ScreenCaptureKit.

## Memory and processor load

We sampled both process trees every 200 ms with the [same measurement method](performance-build118.md#test-design). Footprint is the simultaneous sum for the reader, OCR helper and voice worker. One logical core equals 100% CPU. The loaded means are averages of cycles 1–44. The final cache-only cycle excludes Silero. RSS can include shared mappings more than once.

| Resource | 117 | 119 |
| --- | ---: | ---: |
| Mean loaded footprint, MiB | 825.9 | 823.9 |
| Peak footprint, MiB | 1,009.7 | 1,005.7 |
| Peak summed RSS, MiB | 1,102.3 | 1,108.2 |
| Mean reader / OCR / voice footprint, MiB | 14.8 / 27.1 / 784.1 | 14.6 / 27.5 / 781.9 |
| Mean CPU over active cycles | 18.9% | 19.1% |
| Mean footprint after unloading Silero, MiB | 41.9 | 42.5 |
| Last reader sample after teardown, MiB | 14.4 | 13.6 |

These small CPU and peak memory differences do not establish an efficiency gain. The system-wide GPU counter averaged 16.4%, with P95 of 43% and a maximum of 60% over 1,259 samples. It includes both builds and unrelated workloads. We could not attribute it to a single process.

### Leaks and retained memory

- We ran `heap` and `leaks` during pauses after cycles 1, 12, 23, 34, 44 and 45, then on the readers after teardown. All 12 OCR checks and 10 checks of resident speech workers reported zero leaks. Neither reader retained Foundation audio byte storage in those snapshots.
- During playback `leaks` flagged 31 listener allocations on 117 (1,984 bytes) and 205 on 119 (13,120 bytes). Each count stayed constant through all six snapshots. The heap contained 160 audio listener bindings on each build. Both final reader scans reported **zero leaks**. The reader, voice, capture and worker weak references cleared, and both child processes were gone. This is evidence for the tested lifecycle only.
- **The Vision helper retains reachable memory.** Its UUID counts on 119 rose from 1,401 after cycle 1 to 62,613 after 62,606 Vision calls. Those objects occupied 2,003,616 bytes, about 1.91 MiB. On 117 there were 62,611 after 62,604 calls. Both retained two recognition request objects throughout. The identifiers disappear when the helper exits. This growth still matters for uninterrupted sessions longer than the test.
- The driver called Stop with preparation for the next start disabled. In ordinary use a warm helper can legitimately remain for the next capture.

## Starting OCR

After the long run we repeated the [fresh-process method](performance-build118.md#fresh-ocr-processes) on the final 119 sources. All 40 trials recognized the same first dialogue. Each pair alternated which build ran first. Both versions used the same signed OCR executable. Vision had a warm system cache.

| From a decoded crop, 20 pairs | 117 median / P95, ms | 119 median / P95, ms |
| --- | ---: | ---: |
| First recognized frame | 205.4 / 244.8 | 132.7 / 155.5 |
| First confirmed line | 301.5 / 332.1 | 172.9 / 199.6 |

This measures the path without a prepared helper. Voice loading and window discovery are outside this clock. At the start of the long test the two drivers waited 3.93 s and 4.01 s respectively for both Vision and Silero. No measurement here establishes a sub-three-second first use after an OS update.

## Memory warnings

During cycle 9 of the [12-cycle experiment](performance-build118.md), macOS reported memory pressure. When a request finished generating, Silero was considered idle even while the player was still speaking. Reloading the language models took several seconds. The next requests could then miss the three-second queue deadline. Both builds reached 20 worker launches that cycle.

[Build 119](../../Sources/SubtitleVoice.swift) distinguishes active synthesis from an unused model at a warning. It retains the active Silero process until playback ends and for up to five seconds afterward. A subsequent live generation can reuse that worker. A cached recording cannot extend its lifetime. A warning still cancels speculative preparation, prevents prewarming and releases unused workers. Stop and a critical signal cancel the grace period. Existing handling of unfinished generation under sustained critical pressure is unchanged. The tradeoff is a resident model through short gaps in a live conversation.

### Controlled reproduction

We warmed one Silero worker and replayed all 256 samples of clip 1 at 8 Hz. At slot 6, during the first recording, the driver passed a warning to the voice manager. It repeated the signal every four slots. This did not change system settings. Builds ran sequentially with separate empty audio directories. No frames were skipped. The result applies to this one excerpt.

| Under the same warning schedule | 118 | 119 |
| --- | ---: | ---: |
| Expected replies | 14 | 14 |
| Completed | 7 | 14 |
| Queue expirations | 7 | 0 |
| Silero launches, including initial warm-up | 7 | 1 |

The [integration check](../../Tests/Integration/NextReply.swift) first failed on 117 when the next request waited for playback. After the preparation change, it then reproduced the warning unloading the active voice on 118. On 119 it verified that the next request reused the worker, a quiet period released it and a critical signal released it immediately. The test uses a small stub worker so that it can assert request counts and release independently of model loading time.

## Verification

- All 26 Swift suites, 14 integration programs including live preview, and 30 Python checks passed across the final runs. The macOS speech fixture stalled in Vision while reading its UI snapshot and passed separately with the packaged helper. Library controls were temporarily inaccessible during the first attempts. The standalone rerun passed in both languages. We also reran the four window programs deferred on build 117.
- The [live window test](../../Tests/Integration/Live/RegionPreview.swift) covered the saved-source restart in English and Russian. The [voice scene fixture](../../Tests/Integration/VoiceScenePlayback.swift) played all five station and eight junction lines per language. Its crowded market scenario intentionally prioritizes cast over background speech. It completed six of ten live lines in each language, then six Russian and five English cached lines in the timed scene. All 23 cached recordings in each language also played individually under critical pressure without starting a worker.
- The optimized measurement copies matched the final Swift sources after removing the timing probes. Both the mounted app and local app reported 1.7.3 (119), passed deep strict signature verification and matched in a recursive comparison. The disk image passed checksum verification. The local DMG SHA-256 is `bf6986f8721c6053a8d93cb13853562d56f049d762ff6e45e66a6173b15d4b1a`.
