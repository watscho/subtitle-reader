# Vision recovery and consecutive slow reads on builds 122 and 123

December 15, 2026 · Development builds 1.7.3 (122 and 123) · Apple M5 Pro, 48 GiB

[Version 1.7.4 shipped as build 124](../progress.md#verification-results). Its main executable’s machine code section and both helper binaries matched build 123. The measurements below compare development builds 122 and 123.

[Line timings](performance-build123-events.csv) · [Short-caption trials](performance-build123-stress.csv) · [Stall recovery](performance-build123-recovery.csv) · [Previous comparison](performance-build122.md)

**Build 123 confirmed a one-frame subtitle in 30/30 controlled trials, up from 6/30 on 122.** Both builds confirmed the next reply once in all 30 trials. In a separate test, the mean time from suspending a warmed OCR helper to a successful fresh result fell from 6.20 to 1.82 seconds. A full interruption can still outlast the capture buffer.

## Where the short line was lost

The first excerpt contains «Ну все, ну все! Угомонись, сука.» in slot 154. Slots 153 and 155 have no caption. Slot 156 starts «Уф... Уф!». There were two distinct causes.

- If Vision was processing slot 153, the next blank frame could overwrite the only copy of the line. In all 18 trials with a delayed predecessor, 122 never submitted slot 154 to Vision.
- With a normal predecessor, 122 read the text at delays of 550 and 600 ms, but skipped the second read needed to confirm it. A slow primary read was a poor predictor of the duration of a contrast check.

The [capture queue](../../Sources/SubtitleCapture.swift) now keeps private copies of up to two displaced crops, including each matching NPC region. An early version which just kept the two latest candidates recovered the target only once in three trials with a 500 ms predecessor. Even empty frames had bright edges. Of the earlier two candidates, 123 keeps the one with the higher total contrast across detected strokes. The new candidate takes the second slot. This ranks crops for OCR. It cannot authorize speech.

Each copy is limited to 524,288 pixels including the name region, or 2 MiB of BGRA data before row alignment. The copies are independent of ScreenCaptureKit's buffer pool. The queue drains in timestamp order and admits no additional saved crops before sampling the latest frame. The reader skips a saved crop if it is more than 650 ms old when recognition can start. A resize, suspension, worker failure or stop invalidates the batch. Scheduling from the frame time avoids adding dispatch delay to every following 125 ms interval.

Clear, complete replies can use one more 125 ms interval for a matching second read. With a newer frame waiting, a corroborated reply must finish within 775 ms of observation. The contrast budget now uses the last contrast duration plus 25%, bounded to 62.5–325 ms. There are at most two extended checks per rolling 650 ms and two reads per subtitle crop. Confidence, punctuation, position, language and agreement requirements remain in effect. The [recognition notes](../remote-play-ocr.md#how-recognition-works) describe the exceptions and limits.

### Isolated trials through the capture queue

Each trial supplied slots 145–163 at 8 Hz with a fresh gate and history. The harness held the result of the actual first Vision request until the specified minimum duration had elapsed. The previous and target delays apply to slots 153 and 154. A zero means normal processing. If the target was never processed, its delay was never injected. The trials used separate warmed runs for the two builds without speech. End times include waiting for the earlier crop and the contrast check.

| Previous / target minimum, ms | 122 confirmed | 123 confirmed | 123 time to result, range in ms |
| --- | ---: | ---: | ---: |
| 0 / 340 | 3/3 | 3/3 | 383.8–393.2 |
| 0 / 500 | 3/3 | 3/3 | 544.9–553.9 |
| 0 / 550 | 0/3 | 3/3 | 590.4–593.8 |
| 0 / 600 | 0/3 | 3/3 | 639.8–662.4 |
| 340 / 0 | 0/3 | 3/3 | 286.8–296.9 |
| 500 / 0 | 0/3 | 3/3 | 450.6–456.6 |
| 300 / 300 | 0/3 | 3/3 | 517.1–532.2 |
| 340 / 340 | 0/3 | 3/3 | 598.4–607.0 |
| 450 / 340 | 0/3 | 3/3 | 707.5–715.4 |
| 750 / 0 | 0/3 | 3/3 | 689.8–718.1 |

Build 122 processed 483 of the 570 submitted frames and 123 processed 510. Slot 154 used 18 Vision passes on 122 and 60 on 123. A caption missing from the source samples cannot be recovered. The two-copy limit, 650 ms age limit and contrast ranking can all discard text under heavier or more sustained load.

## Recovery from an unresponsive helper

The [worker](../../Sources/OCRWorker.swift) covers the entire request, including blocked IPC and a possible Vision retry, with one warm deadline of 1.5 s. The first restart waits one sample interval. Consecutive failures wait 0.5, 1, 2, 4 and then 8 s. The reader retries the last image if the source is static. When a new image exists it takes priority.

For each trial we suspended only the test reader's own warmed ReaderOCR process with SIGSTOP just before slot 153. The reader continued receiving frames. We measured wall time from the signal to the recovery notification after a valid result. This includes the wait for the next request, watchdog, relaunch and first valid read. The notification does not imply that every caption during the interruption was recovered.

| Trial | 122 to failure / restart, ms | 123 to failure / restart, ms | Total, s |
| --- | ---: | ---: | ---: |
| 1 | 5,092.6 / 1,179.2 | 1,604.0 / 214.3 | 6.272 → 1.818 |
| 2 | 4,823.3 / 1,304.7 | 1,603.2 / 208.5 | 6.128 → 1.812 |

### Cold Vision limitations

The first request checks for a suspended process every second. A helper blocked on the first write or with less than 100 ms of CPU work still fails the four-second progress check. A sleeping helper with substantial startup work keeps its 60 s ceiling. A genuine stall inside an active system service can still consume this full budget.

We rejected a serial CPU fallback after eight seconds. Three preflight attempts with that prototype failed. A separate CPU-selected request exceeded 65 s and a process sample showed the Apple Neural Engine model compiler on the stack. A later default request finished in 23.30 s. The final watchdog allowed a real preparation taking 32.98 s to complete. These are individual observations with changing OS caches. In the main run, serial preflight took 39.77 s on 122 and 0.12 s on 123. This order favors the second process and cannot measure a cold-start speedup.

## Playback on the four excerpts

The inputs were fresh captures of [clip 1](https://youtu.be/uWcy5yQ9wvc?t=727) for 32 s, [clip 2](https://youtu.be/HGc7_joO3J0?t=2650) for 25 s, [clip 3](https://youtu.be/xzBwLrp3IJI?t=964) for 82 s and [clip 4](https://youtu.be/s0Q0mG750yU?t=737) for 22 s. Each cycle used the same 1,288 crops at 8 Hz on both builds. The 1080p video was displayed at 1,726 × 971. Each crop measured 1,010 × 120 pixels at (358, 790). The observed midpoint for slot 154 was 746.192 s. All capture midpoints were within 59 ms of the intended slot.

The [previous reference](performance-build122-events.csv) supplies 49 lines, assigned voices and ten overlapping replies. The first line is already present at the start of clip 1, leaving 48 measurable onsets per cycle. We checked onset differences on the new frames. Clip 1 line 2 starts at slot 8, clip 2 line 2 at 146 and clip 3 lines 10 and 27 at 249 and 591. Latency runs from the scheduled slot to the first audio buffer scheduled by the player. It excludes device latency. P95 uses nearest rank.

The optimized temporary harness supplied crops to the same submission method as a complete stream frame. For 122 we extracted its existing complete-frame handler without changing its queue logic. Recognition, confirmation, the reader, voice routing, Silero and the muted audio graph ran locally. This improves coverage of pending frame replacement over the previous direct recognition replay. It excludes ScreenCaptureKit transport, console networking and display scaling. Both versions ran on the same Mac with 122 starting five seconds earlier. The first cycle used an empty recording cache and the second reused recordings. Each build received 5 min 22 s of input across the two cycles.


### Main comparison

Both builds completed all 98 expected lines in order with the expected voices. Neither repeated, expired or failed a line. Each used one Silero launch, with 46 live, three prepared and 49 cached starts. Across 96 matched onsets, 91 started earlier on 123. The median of the paired improvements was 41.1 ms. The table shows medians of the separate distributions.

| From visible onset to scheduling | Pairs | 122 median / P95, ms | 123 median / P95, ms |
| --- | ---: | ---: | ---: |
| All timed lines | 96 | 174.5 / 418.5 | 102.6 / 352.4 |
| Live or prepared | 48 | 186.9 / 418.5 | 108.7 / 352.4 |
| Cached | 48 | 156.0 / 388.5 | 94.5 / 312.8 |
| Overlapping dialogue | 20 | 246.7 / 1,412.1 | 194.7 / 1,339.0 |
| Other replies | 76 | 162.0 / 246.1 | 101.1 / 215.3 |
| Clip 1 | 26 | 232.9 / 1,412.1 | 199.5 / 1,339.0 |
| Clip 2 | 4 | 133.0 / 199.1 | 104.3 / 138.0 |
| Clip 3 | 56 | 149.4 / 309.5 | 93.7 / 289.7 |
| Clip 4 | 10 | 171.3 / 225.9 | 110.3 / 126.6 |

[Frame measurements](performance-build123-frames.csv) show where most of the time went. Median / P95 wait from the scheduled slot to entering recognition fell from 33.8 / 113.3 ms to 1.1 / 1.2 ms. The median and P95 from each slot to completed recognition fell from 70.2 / 146.9 ms to 35.9 / 68.3 ms. In this main run, 122 processed 2,545/2,576 frames, with 306 results taking longer than the 125 ms interval. Build 123 processed all 2,576, with a maximum of 120.7 ms. The extra coverage required 2,796 Vision calls against 2,741. The median time inside recognition itself was 34.3 ms on 122 and 34.9 ms on 123. No frame exceeded two calls. The comparison reflects the timing of this submission queue on a Mac receiving precisely spaced crops. The result can differ with irregular screen delivery.

Nineteen of 20 overlapping replies started sooner. Both builds had four starts over 500 ms. Starts over one second fell from three to two. The two remaining cases were clip 1 line 11, at 1,339 and 1,342 ms. Its predecessor still occupies 2.63 s of audio at normal speed and starts only 250 ms earlier in the video. The 2× speed limit is unchanged. For context the muted limiter tap used the [same gap procedure](performance-build122.md#method-and-verification) at amplitude 0.006. The median quiet gap across the 20 overlaps went from 247.5 to 257 ms with a median paired change of zero. This change targets the time before speech enters the queue.


### Two delayed runs with speech

The readers then replayed the whole first excerpt twice with fresh recordings each time. The first control held the primary read of slot 154 for at least 550 ms. The second specified 340 ms for each of slots 153 and 154. On 122 the target slot was replaced before its read could begin in the second control.

| Control | 122 finished | 123 finished | 123 slot 154 read / scheduled, ms | Following start on 122 / 123, ms |
| --- | ---: | ---: | ---: | ---: |
| 550 ms | 13/14 | 14/14 | 593 / 630 | 618 / 1,734 |
| 340 + 340 ms | 13/14 | 14/14 | 600 / 646 | 337 / 1,751 |

In both cases 122 could play the next line sooner because it lost the preceding one. Build 123 queued the recovered speech in order. The timed comparison excludes the missing line and its successor in both controls. No control reported a duplicate or expired line.

### Five additional OCR helpers

In a separate comparison the two readers processed clip 1 twice, each with a fresh then cached pass. Five more helpers processed the same crop sequence at different offsets without pacing. They made 10,083 additional requests in 85 s. Both readers finished 28/28 lines with matching text, voices and order. The extra load had a cost even after queue improvements.

| Under concurrent load | 122 | 123 |
| --- | ---: | ---: |
| Processed / submitted | 505/512 | 512/512 |
| Vision calls | 677 | 711 |
| Slot to recognition over 125 ms | 151 | 17 |
| Wait for recognition, median / P95 in ms | 32.1 / 120.1 | 1.1 / 1.5 |
| Recognition itself, median / P95 in ms | 57.0 / 118.7 | 57.1 / 121.9 |
| Slot to recognition result, median / P95 in ms | 93.7 / 172.9 | 58.1 / 123.0 |
| First scheduled buffer, median / P95 in ms | 265.6 / 1,393.7 | 250.9 / 1,377.8 |
| Starts over one second | 3/26 | 3/26 |

Of 26 timed starts, 22 were earlier on 123. The wait before recognition explains most of the gain. Recognition itself took about as long on both builds and its P95 rose by 3.2 ms. There were no worker errors or voice restarts in this test. These short trials do not establish a long-term memory trend.

## Verification

- All 27 Swift suites and 30 Python tests passed. Four native integration programs covered capture readiness, reader lifetime, window selection and live preview. The initial readiness check failed while the timed harness was also preparing Vision. An isolated rerun after a successful preflight passed with the same assertion and timeout. The timing does not identify a cause.
- [Recovery tests](../../Tests/OCRRecoveryTests.swift) and the [startup fixtures](../../Tests/Integration/check-ocr-startup.sh) exercised cancellation, blocked writes, a stall after reading, an actively loading helper and suspension after CPU work. Suspending the helper after CPU work released preparation in 1.04 s. The intentionally slow valid startup completed. Two consecutive suspensions on a static screen recovered in 3.37 s with one line and a single pair of recovery notifications. Two displaced signed replies arrived in order with the matching NPC names from their original window frames.
- The [live fixture](../../Tests/Integration/Live/RegionPreview.swift) exercised actual ScreenCaptureKit selection, preview handoff, replacement of a stalled OCR process, playback, menu filtering, a speaker change, a short reply and cold restart in English and Russian. The timed YouTube replays are separate from this window test.
- The mounted and local apps both reported 1.7.3 (123). The disk image checksum, deep strict signature checks and recursive comparison passed. The packaged ReaderOCR matched the measured helper by SHA-256. DMG SHA-256 was `ede8b6856c9f7e61f0fbffb5ff9dba622f2fe5581e03da02fec50c08032b500a`.
