# Brief subtitles under load and long waits on builds 120 and 121

December 15, 2026 · Subtitle Reader 1.7.3 · Apple M5 Pro, 48 GiB

[Line measurements](performance-build121-events.csv) · [Controlled delays](performance-build121-confirmation.csv) · [Previous pause comparison](performance-build120.md)

**Build 121 reduced starts over one second from eight to five in 192 timed pairs.** All eight of the previously slow starts moved earlier. Both versions finished all 196 expected lines with the intended voices and no repeats. The new build also confirmed a one-frame subtitle during a controlled 274 ms delay that reproduced the earlier miss on 120. The gains were concentrated in the long waits. Overall P95 rose from 362 to 381 ms.

## One-frame dialogue

The [previous miss](performance-build120.md#the-unconfirmed-subtitle) occurred before the player saw a request. In a new capture, clip 1, line 10 was visible only at slot 154 of the 8 Hz replay. Vision read «Ну все, ну все! Угомонись, Сука.» in one pass. Under load build 120 could run out of time for the matching contrast pass. The gate then held the text for another sample, by which time the words were gone.

In a temporary measurement build, we held the first OCR result for this slot until 274 ms after recognition began. This models a slow primary read. The earlier 274 ms observation measured the whole frame from its scheduled time and did not isolate Vision. The two builds still ran real OCR, the gate, queue and speech. Both skipped slot 155, a blank frame.

| Clip 1, full playback | 120 | 121 |
| --- | ---: | ---: |
| Normal control, completed | 14/14 | 14/14 |
| Delayed first read, completed | 13/14 | 14/14 |
| Vision passes at the delayed slot | 1 | 2 |
| Time to finish processing that frame, ms | 281.9 | 316.7 |
| Unplanned repeats | 0 | 0 |

The extra check cost about 35 ms in this pair. We excluded the missing line and the following reply from the delayed timing pairs. The missing playback had left the next reply with less work ahead of it. Neither this control nor the additional load test below is pooled with the main comparison.

### Where confirmation stops

We also replayed slots 138, 139, 145, 153, 154, 156 and 157 through recognition and the gate with a fresh history for each trial, without speech. A test-only delay held the primary read of slot 154 until the specified minimum elapsed time. Each setting ran twice. All trials used the same caption.

| Minimum first read, ms | 120 confirmed | 121 confirmed |
| --- | ---: | ---: |
| 128 | 2/2 | 2/2 |
| 165, 200, 250, 274 and 300 | 0/10 | 10/10 |
| 340 | 0/2 | 0/2 |

The following «Уф... Уф!» was confirmed in all 14 trials on both builds. A frame never delivered to the reader cannot be recovered with a second pass.

The [capture logic](../../Sources/SubtitleCapture.swift) can now start a second check if the first pass took at most 312.5 ms at 8 Hz and any newer pending frame is within that same limit. This reserves at least half the 650 ms history window for the contrast pass. An extended retry beyond the earlier policy is limited to one per history window. The usual 125 ms retry path and earlier allowance for unsigned lines still apply. The limit stays at two reads. No changes were made to recognition of mirrored images or to the OCR executable.

A matching second pass can also confirm the lower reply when a previously spoken upper row remains in view. The [gate](../../Sources/SubtitleGate.swift) requires two unsigned rows in the established language and a new row of at least 14 normalized characters and three words. The upper row must match both the previous observation and an active occurrence. The gate emits only the addition. This path excludes objectives, two new rows, short fragments and language changes.

## Long waits

The [Game-mode pace calculation](../../Sources/SubtitleQueue.swift) combines the age of the first eligible reply with the time to finish the current line at the selected speed. From one second of projected wait, the speed boost can reach 80% in one 50 ms update, always capped at 2×. The default 1.12× speed previously reached 1.96× in two updates. Slower settings still scale the boost relative to the selected rate. Movie mode, the return to normal speed, the three-second deadline and the rule protecting a foreground voice from background-only pressure are unchanged. Playback finishes the current recording before starting the next one.

| Four cycles of the four excerpts | 120 | 121 |
| --- | ---: | ---: |
| Completed in order with expected voices | 196/196 | 196/196 |
| Duplicate starts, expirations, OCR errors | 0 | 0 |
| New synthesis / prepared / cache | 91 / 7 / 98 | 90 / 8 / 98 |
| Frames processed | 5,152/5,152 | 5,152/5,152 |
| Frames finished over 125 ms after their slot | 2 | 2 |
| Vision passes | 5,563 | 5,558 |
| Silero launches | 1 | 1 |
| Timed starts over 500 ms | 8 | 8 |
| Timed starts over one second | 8 | 5 |

| Matched population | Pairs | 120 median / P95, ms | 121 median / P95, ms | Earlier on 121 |
| --- | ---: | ---: | ---: | ---: |
| All timed lines | 192 | 112.1 / 362.2 | 110.6 / 380.6 | 98 |
| Live synthesis including early preparation | 96 | 122.6 / 376.7 | 121.3 / 391.2 | 51 |
| Cached playback | 96 | 93.6 / 335.0 | 95.9 / 361.5 | 47 |
| Overlapping replies | 40 | 212.6 / 1,486.1 | 240.2 / 1,456.9 | 26 |
| Queue wait only, overlapping replies | 40 | 76.7 / 1,293.7 | 89.2 / 1,265.3 | 22 |
| Other replies | 152 | 105.0 / 225.2 | 107.4 / 222.2 | 72 |
| Clip 1, lines 2 and 11 | 8 | 1,281.0 / 1,508.9 | 1,232.1 / 1,482.4 | 8 |

| Clip 1, start after first visible frame | Cycle 1 live | Cycle 2 cache | Cycle 3 live | Cycle 4 cache |
| --- | ---: | ---: | ---: | ---: |
| Line 2, 120 → 121, ms | 1,076 → 1,022 | 1,008 → 952 | 1,025 → 978 | 1,013 → 982 |
| Line 11, 120 → 121, ms | 1,486 → 1,442 | 1,492 → 1,457 | 1,509 → 1,482 | 1,486 → 1,465 |

Line 2 was confirmed in slot 9 on every 121 pass and slot 10 on every 120 pass. Median time to enqueue fell from 169 to 87 ms, while median time in the queue increased from 843 to 885 ms because the preceding recording was still playing. The median start moved from 1,019 to 980 ms. Line 11 was confirmed in slot 157 on both builds. Its median queue wait fell from 1,295 to 1,267 ms and its start from 1,489 to 1,461 ms. It followed a roughly 2.7 s recording with only 250 ms between the two visible onsets. Finishing that recording at up to 2× still leaves a substantial wait.

The median paired saving for the eight slow starts was 39.4 ms. Across all overlaps it was 8.4 ms. The two distributions had different middle values, and the median across overlaps on 121 was 27.6 ms higher. Overall P95 rose by 18.4 ms. Eight starts above 500 ms occupy less than 5% of the timed sample, so the overall P95 reflects other lines. There is no evidence of a general speedup across all scenes.

## Additional OCR load

We repeated clip 1 twice, starting 120 five seconds before 121, once with fresh synthesis and once with cached speech. Five additional OCR helpers read the same crops continuously, offset by 49 frames from each other. Together they made 9,971 requests in 85 seconds. There was no artificial delay. Both test readers completed all 28 lines in order with the expected voices and no repeats. Both processed all 512 frames and confirmed slot 154 twice. The injected delay above was needed to reproduce the specific missed line.

| Clip 1, two passes with five extra helpers | 120 | 121 |
| --- | ---: | ---: |
| Frames completed over 125 ms after their slot | 16 | 13 |
| Starts over one second among 26 timed lines | 4 | 3 |
| All timed lines, median / P95, ms | 228.8 / 1,530.2 | 230.1 / 1,494.5 |
| Eight overlaps, median / P95, ms | 717.7 / 1,535.6 | 681.7 / 1,499.1 |
| Line 2, median start, ms | 1,091.9 | 1,023.8 |
| Line 11, median start, ms | 1,532.9 | 1,496.8 |

Seven of eight overlapping replies started earlier on 121, including the four longest waits. This is a separate, small sample.

## Method and verification

We recaptured the burned-in Russian subtitles of [clip 1](https://youtu.be/uWcy5yQ9wvc?t=727) (32 s), [clip 2](https://youtu.be/HGc7_joO3J0?t=2650) (25 s), [clip 3](https://youtu.be/xzBwLrp3IJI?t=964) (82 s) and [clip 4](https://youtu.be/s0Q0mG750yU?t=737) (22 s). Both versions used the same 1,288 crops per cycle. The 1080p video was sampled in a 1,726 × 971 viewport at (358, 790) with a 1,010 × 120 crop. Each sample was within 33 ms of its slot. We selected the visually verified one-frame line at slot 154. Clip 2 line 2 first appeared at slot 145, one slot earlier than in the previous capture. The 49 expected voices and the ten overlapping replies came from the [prior test](performance-build120-events.csv).

The four main cycles per build cover 10 min 44 s of source material. The optimized readers ran concurrently on the same Mac, 121 starting five seconds earlier. The temporary test copies added measurements at playback, completion and expiry. There was no injected delay during the main run. Both used the same signed OCR helper, warmed Russian Silero, Game mode, cast priority, the default 1.12× rate and separate disposable profiles. Odd cycles cleared generated recordings and even cycles reused them. The driver skipped a slot if it was over 125 ms late. Local test, compilation and packaging work overlapped some of the runs. The differences in input frames and system load limit comparisons with earlier reports.

Times run from the first sampled appearance to scheduling the first audio buffer with volume at zero. They exclude capture transport, output hardware, acoustic onset and up to one sampling interval before the visible frame. The first line in clip 1 was already visible on entry and counts toward coverage only. P95 uses nearest rank. The CSV separates the full comparison (`run`), single-scene control (`pilot`), delayed read (`lag`) and extra readers (`load`). The paired flag selects comparable start times within each test. These measurements do not establish live console latency or cover the full videos.

- The original code failed the new [retry budget](../../Tests/RemotePlayFramesTests.swift), [two-row confirmation](../../Tests/SubtitleGateTests.swift) and [pace](../../Tests/SubtitleQueueTests.swift) checks. All three passed on 121.
- In the [bilingual voice test](../../Tests/Integration/VoiceScenePlayback.swift), Station completed 5/5 and Junction 8/8 per language, both live and cached. Market completed 7/10 Russian and 6/10 English lines on each pass, including all four priority voices. Each language also played all 23 cached recordings individually during simulated critical pressure, without relaunching the worker. In a separate listening check, the two Aidar samples from build 120 remained intelligible at fixed rates of 1.96× and 2× through offline AVAudioUnitTimePitch. This small check does not assess every voice or a live rate change.
- All 27 Swift suites, 30 Python tests and the English and Russian live-window checks passed. The combined dialogue-library UI test initially timed out with an empty list of accessible controls. Separate English and Russian checks passed, the latter with a fresh application accessibility reference per scan. The library test now uses the same lookup as the character roster and voice picker tests. The combined rerun passed in both languages with the original assertions and timeouts. All 14 integration programs passed across the final checks.
- The mounted installer and local app both reported 1.7.3 (121), matched by directory comparison and passed deep strict signature verification. The DMG passed checksum verification. SHA-256 was `352f743bb8023022dc19b66a52f62a4706e1c1a47782d54f59fbf31c8c922338`.
