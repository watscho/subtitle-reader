# Adjacent Silero lines and brief Remote Play subtitles on builds 121 and 122

December 15, 2026 · Subtitle Reader 1.7.3 · Apple M5 Pro, 48 GiB

[Line measurements](performance-build122-events.csv) · [Output gaps](performance-build122-gaps.csv) · [Controlled delays](performance-build122-confirmation.csv) · [Previous comparison](performance-build121.md)

**Build 122 started 33 of 40 overlapping replies sooner.** For the two previously slowest transitions, the median gap in the recorded player output fell from 214.5 to 102.5 ms across eight pairs. The effect was smaller across all 40 transitions. Both builds completed all 196 lines of the main comparison. The new build also recovered a one-frame caption after an isolated 340–500 ms delay in the first OCR read. Both missed it at 550 ms.

## What changed in playback

Shortening the audio alone did not consistently shorten the gap at the output. In an initial pair of isolated clip 1 runs, the quiet interval at line 11 was 210 ms on 121 and 213 ms with the revised pause filter alone. The tests below use the final transition logic.

- The [filter](../../Sources/SileroPauseFilter.swift) preserves the start of the recording. It classifies 5 ms windows only after a voice peak of at least 1,024 on the 16-bit scale. A quiet window must stay at or below 1% of the preceding peak, capped at 144. This can still include very soft sounds.
- A quiet ending of at least 80 ms retains 30 ms including a 5 ms fade. On 121, the threshold was 120 ms and the retained duration was 60 ms. This applies to automatic Game dialogue even if the next subtitle has yet to appear.
- A pause inside speech must still reach 160 ms before shortening. When the [queue](../../Sources/SubtitleQueue.swift) has a reply eligible to affect the pace, the filter preserves 45 ms beside each word and joins the edges over 5 ms. This gives 95 ms at normal speed and about 48 ms at 2×. Otherwise it keeps 125 ms. Already scheduled speech stays in place. Background chatter alone cannot trigger the shorter internal pause for a prioritized foreground voice.
- The [player](../../Sources/SubtitleVoice.swift) normally waits for `dataPlayedBack`. When the current foreground line has a trimmed ending and a waiting reply has a ready 24 kHz recording, it requests `dataRendered` on the final quiet buffer. It checks eligibility again at the callback. Every preceding sample has passed through the player node by that point. The engine stays running so effects and the output device can finish while the reader schedules the next line. A new phrase ID prevents late callbacks from completing a later recording. This boundary comes **before** the last samples reach the speakers. Completion timestamps on the two versions are therefore unsuitable for measuring the audible gap.
- [Preparation](../../Sources/DialogueAudioSynthesis.swift) tracks duration and sample rate together. A cancelled preparation loses both. Playback still rechecks the route and cache entry. The 2× cap, three-second deadline and stored recordings are unchanged. Movie mode, manual replay, objectives, auditions and explicitly selected tracks bypass this filter.

## Output and latency

Both versions completed 196/196 expected lines in order with the intended voices. Neither repeated or expired a reply in the main comparison. Each processed all 5,152 frames with five finishing more than 125 ms after their scheduled slot. There were 5,549 Vision requests on 121 and 5,548 on 122. Both launched Silero once. The routes on 121 were 90 live, eight prepared and 98 cached. On 122 they were 92 live, six prepared and 98 cached. The cached route count excludes speculative cache lookups.

| Matched measurements | Pairs | 121 median / P95, ms | 122 median / P95, ms | Lower on 122 |
| --- | ---: | ---: | ---: | ---: |
| All timed starts | 192 | 118.2 / 371.3 | 116.9 / 365.7 | 100 |
| Live or prepared | 96 | 130.3 / 383.6 | 126.8 / 387.1 | 48 |
| Cached | 96 | 100.2 / 338.7 | 96.3 / 305.7 | 52 |
| Overlapping replies | 40 | 214.7 / 1,459.7 | 207.5 / 1,337.8 | 33 |
| Queue wait only, overlapping replies | 40 | 62.9 / 1,257.9 | 54.1 / 1,126.5 | 30 |
| Other starts | 152 | 116.3 / 221.3 | 115.3 / 227.9 | 67 |
| Quiet interval before an overlapping reply | 40 | 255.5 / 722 | 249 / 723 | 25 |

The median paired start improvement on overlapping replies was 12 ms. Their P95 fell by 122 ms. Eight starts still exceeded 500 ms on each version. Five exceeded one second on 121 and four on 122. The differences outside the long waits were small and mixed. The P95 for other starts rose 6.6 ms. Across all overlaps the median paired gap reduction was 17 ms, but the longest gaps changed little. Gaps over 500 ms increased from eight to ten. The 32 transitions outside the two slowest exchanges had a median paired gap reduction of 3.5 ms.

| Excerpt | Timed pairs | 121 median / P95 start, ms | 122 median / P95 start, ms | Earlier on 122 |
| --- | ---: | ---: | ---: | ---: |
| 1 | 52 | 202.3 / 1,459.7 | 199.6 / 1,337.8 | 28 |
| 2 | 8 | 113.9 / 217.5 | 105.6 / 130.0 | 5 |
| 3 | 112 | 106.0 / 313.3 | 106.8 / 293.1 | 59 |
| 4 | 20 | 105.9 / 137.4 | 98.6 / 142.6 | 8 |

### The two slowest transitions

Only clip 1 lines 2 and 11 used the earlier callback in this sample. The other replies usually arrived after the ending was already scheduled or the previous player had drained. The two slow transitions were identified on [build 121](performance-build121.md) before this comparison. All eight starts moved earlier, with a median paired saving of 126.5 ms. The median start of line 2 fell from 989 to 865 ms. Line 11 fell from 1,471 to 1,343 ms. The preceding recording still needed 2.63 s at normal speed and the two sampled subtitle onsets were only 250 ms apart. At the 2× ceiling the spoken words still take most of the available time.

| Clip 1, cycle | Line 2 start, ms | Line 2 quiet gap, ms | Line 11 start, ms | Line 11 quiet gap, ms |
| --- | ---: | ---: | ---: | ---: |
| 1, live | 1,031 → 922 | 201 → 115 | 1,483 → 1,352 | 226 → 105 |
| 2, cached | 976 → 850 | 217 → 122 | 1,460 → 1,333 | 212 → 97 |
| 3, live | 996 → 876 | 207 → 89 | 1,491 → 1,349 | 218 → 98 |
| 4, cached | 982 → 854 | 227 → 121 | 1,455 → 1,338 | 187 → 100 |

At the primary amplitude threshold of 0.006, the median quiet interval across these eight transitions fell from 214.5 to 102.5 ms. The median paired reduction was 110.5 ms. All eight were shorter at each threshold checked. At 0.003 the medians were 202.5 and 91 ms. At 0.012 they were 231 and 122.5 ms. These are measurements of the audio signal before the device, independent of how the player reports completion.

## The short subtitle under load

In clip 1 at slot 154 Vision read «Ну все, ну все! Угомонись, Сука.» on a single 8 Hz sample. The app needs agreement with a second reading to accept it immediately. On 121 the 312.5 ms cutoff could prevent that second reading.

The [new budget](../../Sources/SubtitleCapture.swift) reserves the duration of the preceding primary read, bounded to 125–325 ms, within the 650 ms history window. Both the primary elapsed time and difference from the newest waiting frame must fit in the remaining time. After a normal read the limit is 525 ms. Two consecutive 340 ms reads do not qualify. At most one extended check runs per history window. The ordinary two-pass limit, orientation, confidence, text agreement and final frame validity checks remain in place. An unusually slow second pass can still run past the estimate.

### Delayed first read with speech

The test held the result of the primary read of slot 154 until at least 340 ms had elapsed. The other slots ran at normal speed.

| Clip 1, one pass | 121 | 122 |
| --- | ---: | ---: |
| Lines completed in order | 13/14 | 14/14 |
| Reads of slot 154 | 1 | 2 |
| Slot to processed frame, ms | 347.8 | 381.0 |
| Skipped slots | 155 | 155, 156 |
| Confirmation of «Уф... Уф!» | 157 | 158 |
| Unplanned repeats | 0 | 0 |

Build 122 scheduled the recovered line at 419 ms. It skipped one additional frame, confirmed the next reply one sample later and started that reply at 1,577 ms. On 121 the next reply started at 245 ms because its predecessor had been lost. The comparison excludes both of these lines from paired latencies for this control.

### Controlled delay sweep

After playback the same warmed OCR processes ran a separate test without speech. Each setting used slots 138, 139, 145, 153, 154, 156 and 157 with fresh history and a new gate. We imposed a minimum primary read time only on slot 154. These trials intentionally supplied every listed frame. They isolate confirmation from frame replacement. Each row aggregates three trials per delay.

| Minimum first read, ms | 121 confirmed | 122 confirmed |
| --- | ---: | ---: |
| 128, 165, 200, 250, 274, 300 | 18/18 | 18/18 |
| 340, 400, 450, 500 | 0/12 | 12/12 |
| 550 | 0/3 | 0/3 |

Both builds confirmed the following «Уф... Уф!» exactly once in all 33 trials. This is one caption at multiple delays. The cases at 550 ms, consecutive slow reads and frames that never reach recognition remain outside the demonstrated recovery range.

### Five additional OCR helpers

The two readers replayed clip 1 twice, starting five seconds apart. Five more helpers processed the same crops continuously, offset by 49 frames. They completed 10,196 requests in 85 seconds. There was no injected delay. Both readers handled all 512 frames and completed all 28 lines in order with the expected voices and no duplicates. Both saw the one-frame line on both passes.

| Clip 1 with additional load | 121 | 122 |
| --- | ---: | ---: |
| Frames completed more than 125 ms after their slot | 15 | 7 |
| Starts over one second out of 26 timed | 3 | 2 |
| All timed starts, median / P95, ms | 215 / 1,479 | 223 / 1,381 |
| Eight overlaps, median / P95, ms | 691 / 1,507 | 636 / 1,383 |
| Queue wait for those overlaps, median, ms | 527 | 455 |
| Line 2 / line 11, median start, ms | 1,031 / 1,493 | 930 / 1,382 |

Five of eight overlapping replies started sooner, including all four long waits. The overall median increased by 8 ms. This is a separate small sample.

## Method and verification

The inputs were new captures of the same four excerpts with Russian text visible in the picture. [Clip 1](https://youtu.be/uWcy5yQ9wvc?t=727) spans 32 s, [clip 2](https://youtu.be/HGc7_joO3J0?t=2650) 25 s, [clip 3](https://youtu.be/xzBwLrp3IJI?t=964) 82 s and [clip 4](https://youtu.be/s0Q0mG750yU?t=737) 22 s. Each cycle used the same 1,288 subtitle crops in both versions. The 1080p video was displayed at 1,726 × 971 with a 1,010 × 120 crop starting at (358, 790). We selected the visually verified one-frame caption at 746.205 s for slot 154. All samples were within 46 ms of the corresponding 8 Hz slot. Clip 3 line 27 first appeared at slot 590, one slot earlier than in the prior capture. The 49 expected voices and ten overlapping replies come from the [previous test](performance-build121-events.csv).

Both versions ran concurrently on one Mac after serial preflight with 121 starting five seconds earlier. The temporary optimized copies added timestamps, outcome counters, a test-only delay for the specified slot and an optional tap on the limiter output. Four cycles cover 10 min 44 s of source material per build. Odd cycles used fresh synthesis, even cycles reused those recordings. The default Game rate was 1.12×, with character priority, warmed Silero and separate temporary profiles. Other local tests overlapped part of the run. These figures describe excerpts and local playback, not complete videos or live PS Remote Play sessions.

We recorded only the reader's mono 24 kHz output after the time and pitch effects, before the muted main mixer. This is separate from the scheduling timestamps. For each of the ten previously identified overlaps per cycle we located the transition near the scheduled start of the reply. The gap counts consecutive 1 ms bins with all absolute amplitudes at or below 0.006 of full scale between active bins. The search uses the longest quiet interval that intersects the range from 40 ms before to 70 ms after the scheduled start, relative to the first start in that recording. The gap file also includes thresholds of 0.003 and 0.012. A quiet consonant can fall below the threshold. Some pairs had a natural gap because the previous voice had finished by the time the reply was confirmed.

In the first cycle we listened to the actual changing-rate output around clip 1 lines 2 and 11. Both replies and the preceding words were distinguishable, with no obvious click or collision. The opening interjection of line 9 sounded unusual on both versions. This small listening check cannot establish intelligibility for every voice, tuning, speaker or output device.

The driver used the real signed OCR helper, recognition, subtitle gate, reader, queue, Silero and audio graph. It supplied the crops directly and skipped any slot more than 125 ms late. It did not reproduce ScreenCaptureKit transport, display scaling on a console, or the live replacement of pending frames. The first line of clip 1 was already visible on entry and counts only toward coverage. Latencies run from first sampled appearance to scheduling the first audio buffer. They exclude up to one earlier sampling interval and output hardware. P95 uses nearest rank. The event file marks comparable starts with `paired=1`. Its `rendered_handoff` is on the outgoing line. The output gap file identifies the incoming line and whether its predecessor used the earlier callback.

### Interruptions and checks

- The original code failed the new 340 ms [confirmation budget](../../Tests/RemotePlayFramesTests.swift) and [pause](../../Tests/SileroPauseTests.swift) checks. The final code passed both, the [queue](../../Tests/SubtitleQueueTests.swift), [prepared audio and cancellation](../../Tests/VoicePressureSynthesisTests.swift) and [adjacent playback](../../Tests/Integration/NextReply.swift) checks.
- During development an early pilot and two sweep attempts encountered stalled Vision requests or failed preflight. A process sample of a waiting helper showed the Apple Neural Engine model compiler. In another interrupted comparison, both readers returned `TextRecognition.CRImageReaderError` on clip 3 after slots 216 and 174. A separate recovery test intentionally stalled its own helper during that comparison. The timing does not establish a cause. The measurement harness exits on an unhandled OCR error. The application has [its own recovery path](../remote-play-ocr.md#recovery-after-a-stalled-request). We excluded the interrupted runs, separated the fault tests, and restarted the paired comparison from clip 1. Warm preflight took 128 and 116 ms in the completed run. The earlier startup stalls remain a risk.
- The [bilingual scene test](../../Tests/Integration/VoiceScenePlayback.swift) completed all five Station and eight Junction cues per language with live synthesis and with cached playback under simulated critical pressure. Market completed 7/10 Russian and 6/10 English lines each time, including all four priority replies. These omissions concern background queue policy in a separate fixture with no OCR. Each language also played all 23 cached recordings individually with the worker unloaded.
- All 27 Swift suites, 14 integration programs and 30 Python tests passed across the final checks. The roster and library UI runs intermittently lost accessible controls. Separate reruns passed in English and Russian with unchanged assertions. The first live preview timed out after 90 seconds waiting for the first caption. A separate 216 ms Vision preflight succeeded, then the original live check passed with unchanged timeouts. The [live window test](../../Tests/Integration/Live/RegionPreview.swift) exercised preview, handoff, replacement of a deliberately stalled helper, short dialogue, speaker changes and restart in both languages. These live fixtures are separate from the timed video excerpts.
- Ran `./package.sh`. The mounted and local apps both reported 1.7.3 (122), matched by directory comparison and passed deep strict signature checks. The DMG passed checksum verification. SHA-256 was `06acd98854bf3d1401416777cd1c5ba5b0f51e0aa79d2bb33e125b5e9312f2c6`. The packaged OCR helper matched the one used in both tests.
