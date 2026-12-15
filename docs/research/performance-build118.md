# Next reply, OCR startup and memory on builds 117 and 118

December 15, 2026 · Subtitle Reader 1.7.3 · Apple M5 Pro, 48 GiB

[Line timings](performance-build118-events.csv) · [Cycle measurements](performance-build118-cycles.csv) · [Ten-second samples](performance-build118-memory.csv) · [Heap checks](performance-build118-retained.csv) · [Startup trials](performance-build118-startup.csv)

**Build 118 eliminated the repeat in clip 4.** It completed all 392 lines in the first eight cycles. A later spell of system memory pressure caused both builds to reload the voice model repeatedly. We stopped this comparison after 12 full cycles and the second heap checks. The last four cycles remain in the data. These results prompted a further change to worker lifetime in build 119.

| Across 12 cycles, 588 expected lines per build | 117 | 118 |
| --- | ---: | ---: |
| Correct text and voice | 567 | 570 |
| Wrong voice on the first playback | 1 | 0 |
| No playback of those words | 20 | 18 |
| Extra starts of the same line | 11 | 0 |
| Expired queue entries | 21 | 18 |
| Silero starts | 28 | 25 |
| Frames skipped out of 15,456 | 69 | 84 |
| OCR errors | 0 | 0 |

In cycle 11 on 117 the original line from «Кэл» expired. Only the misread name reached playback, with the wrong voice. We counted this as one incorrect assignment. In each of the other 11 cycles both readings played. All 579 scheduled lines on 117 and all 570 on 118 finished.

| Paired starts | Pairs | 117 median / P95, ms | 118 median / P95, ms |
| --- | ---: | ---: | ---: |
| All known onsets in cycles 1–8 | 384 | 146.1 / 581.9 | 139.8 / 535.7 |
| Overlaps in cycles 1–8 | 80 | 422.0 / 1710.5 | 385.8 / 1651.2 |
| All known onsets in cycles 1–12 | 550 | 170.7 / 1694.2 | 170.1 / 1649.4 |
| Overlaps in cycles 1–12 | 114 | 439.1 / 1745.5 | 387.3 / 1652.8 |
| Request to first PCM for prepared lines | 44 | 34.9 / 94.2 | 0.9 / 1.8 |

Build 118 started 103 of the 114 matched overlaps sooner. Silero prepared 45 recordings that were subsequently used. One had no matching playback on 117. The delay after a recording was requested is only part of the user-visible wait. The longest waits still involved a preceding recording or a cold model. On cycle 9 alone, each build reached 20 model launches in total. Build 117 lost 18 lines that cycle and 118 lost 16. An independent English speech test under a warning had four launches and finished 4/5 quiet lines. It finished 5/5 on one launch after pressure returned to normal.

In the paired heap snapshots at cycles 1 and 12, neither build retained any of the earlier growing Foundation audio buffers. All four OCR checks and three completed Silero checks reported zero leaks. The cycle 12 Silero scan on 117 returned no data. The listener allocations in the running audio graph persisted. OCR retained about one UUID per Vision pass. Both drivers were terminated after cycle 12, so these snapshots cannot establish post-shutdown behavior.

## How playback changed

The [reader](../../Sources/SubtitleReader.swift) can ask a resident, idle Silero worker to synthesize the first eligible queued reply during foreground playback. It does this in Game mode with normal memory pressure and more than 80 ms of audio remaining. The [synthesis coordinator](../../Sources/DialogueAudioSynthesis.swift) uses one private partial file, checks the recording key and profile directory again at dequeue and can follow an unfinished write. A change of voice, policy, speaker or queue head can discard the work. Stop and memory warnings cancel it. The original queue still owns the actual playback decision. No second model is required.

The [pace controller](../../Sources/SubtitleQueue.swift) updates when the first pending reply arrives. It uses the known duration of a cached or prepared reply when available. The upward adjustment for a projected wait above 400 ms now reaches the cap sooner. The selected speed was 1.12×. The maximum increase is still 75%, or 1.96× at that speed, with an absolute maximum of 2×. A long recording can still hold up the next one. These comparisons measure the combined effects of preparation and pacing.

### The extra voice in clip 4

The last line, «Кэл: Но мне... мне надо...», stays visible from slot 167 through 175. The final image still says «Кэл». Both Vision passes can return «Кол» at slot 175. The reader treated it as another person and scheduled the words again with the default voice. The pilot caught the same extra playback on both builds. We stopped it after one complete cycle and part of the second, added a [failing check](../../Tests/SubtitleGateTests.swift), changed the [gate](../../Sources/SubtitleGate.swift), then restarted both measurements from scratch.

The GTA VI preset with Remote Play enabled now keeps one occurrence through this specific name change while the normalized words remain continuously visible. A later correct reading can update the queued speaker without playing the words twice. The check covers the reverse correction, changed dialogue, a different speaker, a blank frame and another profile. It deliberately does not treat arbitrary short names at edit distance one as interchangeable.

## Fresh OCR processes

When starting a saved Remote Play region without any prepared helper or pending warm-up, build 118 starts OCR on the first actual crop. An existing warm-up or reusable preview worker still takes precedence. The [live window check](../../Tests/Integration/Live/RegionPreview.swift) stops capture, changes the words and starts the saved region again with no warm-up. The test runner wraps this fixture in a temporary app so ScreenCaptureKit can identify its window.

We alternated the order of 117 and 118 for 20 pairs during the load test. Each trial launched a new process, decoded the same first crop from clip 1 before the clock started, and ran the corresponding recognition path. The baseline prepared Vision with the bilingual image before the first crop. The candidate went straight to that crop. A second observation could begin at the next 125 ms slot or as soon as the first completed if already late. All 40 trials confirmed the same text. Times exclude window discovery, stream setup and speech. These trials ran before the final change for «Кэл», on a line without a speaker.

| Elapsed from a decoded crop | 117 median / P95, ms | 118 median / P95, ms |
| --- | ---: | ---: |
| First recognized crop | 203.1 / 261.3 | 124.0 / 154.3 |
| Confirmed dialogue | 285.4 / 322.1 | 163.1 / 197.1 |

The OS had already cached its Vision model. This does not measure the first compilation after an OS update. The earlier [long first-use stall](performance-build117.md#ocr-startup) remains a separate risk. [All 40 trials](performance-build118-startup.csv)

## Test design

We sampled the same intervals as the [previous comparison](performance-build117.md#test-design) from muted 1080p YouTube gameplay with player captions off. The rendered area was 1726 × 971. Each image was a 1010 × 120 strip at (358, 790). We aligned shorter playback segments by source time. Both builds received the same 1,288 ordered samples per cycle at 8 Hz.

| Source interval | Frames | Expected lines |
| --- | ---: | ---: |
| [1 · 12:07–12:39](https://www.youtube.com/watch?v=uWcy5yQ9wvc&t=727s) | 256 | 14 |
| [2 · 44:10–44:35](https://www.youtube.com/watch?v=HGc7_joO3J0&t=2650s) | 200 | 2 |
| [3 · 16:04–17:26](https://www.youtube.com/watch?v=xzBwLrp3IJI&t=964s) | 656 | 28 |
| [4 · 12:17–12:39](https://www.youtube.com/watch?v=s0Q0mG750yU&t=737s) | 176 | 5 |

- The capture midpoint was within 62.5 ms of the slot apart from the one-frame reply at slot 154 of clip 1. We deliberately selected the visible frame about 69 ms early to retain that test case. No input sample was reused within a cycle. Onsets for lines 8, 15, 16, 22 and 24 in clip 3 moved one slot later than in the earlier capture. We checked the images at those boundaries. The first line of clip 1 was already visible, so it counts toward completion only.
- We used optimized copies of the local 117 and 118 Swift sources with timestamps at enqueue, first PCM, scheduling and completion, plus preparation markers on 118. The two replay processes ran on the same Mac, starting about six seconds apart, with separate temporary libraries. Both used the same OCR executable, actual Vision requests, Russian Silero voices and the normal audio player at zero output volume. The test bypassed the network and screen stream during playback. There was no live PS Remote Play session.
- One cycle contains 161 seconds of source material. The player drains at the end of each clip. After each cycle the reader pauses for five seconds. Odd cycles start with an empty generated audio directory. Even cycles reuse the previous recordings. Other software, compilation, test apps and system memory pressure could affect timings, especially early in the run.
- The 10 overlap lines were fixed in advance, as in the [117 report](performance-build117.md#overlapping-dialogue). They are lines 2, 6, 10 and 11 in clip 1 and lines 4, 11, 12, 22, 23 and 24 in clip 3. Paired timings include only the first correct completed playback on both builds. Extra starts and missing lines are counted separately. The clock starts on the first sampled frame showing a line and ends when the player schedules its first audio buffer. This excludes the time before sampling, console transport and output device latency. No listening test established intelligibility at peak speed. P95 uses the nearest rank.
- A separate sampler read physical footprint, resident memory and cumulative CPU time from the replay process and its OCR and speech children roughly every 200 ms. CPU percentages use one logical core as 100%. Memory totals sum physical footprints at each observation. RSS is reported separately because shared mappings can be counted more than once. Resting readings use the final two seconds of the pause. GPU samples from the system accelerator every six seconds cover the whole Mac with both builds running.
