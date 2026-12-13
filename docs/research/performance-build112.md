# Build 112 fast dialogue and OCR timing

December 13, 2026 · Subtitle Reader 1.7.2 · Apple M5 Pro, 48 GiB · macOS 27.2.1

**The longer video yielded the same 28 replies in both builds.** The queue change recovered three lost replies in the separate Junction stress test. Reducing redundant Vision calls saved processing time on stable captions. The improvement in detecting a new line was much smaller.

[Quality plan](../core-quality-plan.md) · [Build 111 and the shorter scene](performance-build111.md)

## Recorded gameplay

We replayed approximately [16:04–17:26 of Kuplinov's GTA 6 Part 03](https://www.youtube.com/watch?v=xzBwLrp3IJI&t=964s) with PS Remote Play closed. The source was the visible Russian dialogue strip in the game, with YouTube captions off. We excluded the commentary and transcript. The segment includes the 11 lines from the previous test and 17 more. It is one scene with three speakers.

The rendered picture measured 1726 × 971. We sampled a 1010 × 120 strip at (358, 790) relative to that picture. We chose the nearest of 1,026 temporary browser samples to each 125 ms tick over 82 seconds. The two builds received the same 656 slots, with 655 distinct source samples and a maximum sampling offset of 78 ms. The first line was already visible. We scored its playback but excluded its onset from timing.

The manually checked first visible sample indices, starting at zero, were `0, 30, 54, 60, 91, 138, 161, 171, 213, 240, 263, 272, 287, 300, 314, 323, 338, 390, 413, 423, 440, 457, 492, 501, 536, 553, 582, 630`. Each line was confirmed on the next sample. The builds returned the same text, names and confirmation indices. No first appearance used a reused OCR result. This checks occurrences and routing, without estimating a character error rate.

## Recognition

The optimized replay warms Vision on the crops, resets its frame history, then measures each decoded crop through the local helper and gate. The reader can now reuse a reliable, named caption after three matching observations. It compares fine bright strokes over the entire crop on each reuse and runs full recognition again after at most two skipped requests. A blank result with no text edges no longer triggers a mirrored check when direction is already known. [Recognition rules](../remote-play-ocr.md#how-recognition-works)

| Run in execution order | Vision calls | Total processing | Per crop P50 / P95 / max, ms | First visible sample to confirmation P50 / P95, ms |
| --- | ---: | ---: | ---: | ---: |
| 111 | 739 | 25.57 s | 39.66 / 53.70 / 76.86 | 165.99 / 177.18 |
| 112 before error recovery change | 542 | 17.25 s | 32.99 / 45.29 / 67.41 | 157.68 / 168.72 |
| 112 final | 542 | 17.46 s | 33.32 / 47.27 / 66.62 | 159.88 / 172.66 |
| 111 repeat | 739 | 22.45 s | 33.82 / 43.64 / 65.18 | 159.56 / 165.89 |

In both orders 167 samples reused a reading. Total processing fell by 33% in the first comparison and 22% in the reverse comparison. The 27% reduction in Vision requests includes both reuse and fewer retries. The confirmation interval still costs one sample. On the reverse run build 111 had a slightly lower median onset latency and a lower P95. Results are sensitive to competing work. Totals are sums of elapsed processing times, independent of the 82-second playback duration.

### Load and recovery

We ran additional copies of build 111 on the same subset alongside the measured reader. The first pair used 111 then the 112 candidate. The second used final 112 then 111. All four paired comparisons preserved the same confirmed events.

| Extra readers | Samples / replies | First pair P95, 111 → 112 | Second pair P95, 111 → 112 |
| --- | ---: | ---: | ---: |
| 2 | 224 / 13 | 53.47 → 47.97 ms | 58.81 → 55.20 ms |
| 5 | 96 / 7 | 71.79 → 94.71 ms | 78.19 → 82.48 ms |

No crop in these completed batches took over 125 ms. With five extra readers the upper tail worsened in both orders. This is an artificial contention test. We could not reproduce the earlier [468 ms spike](performance-build111.md#timing-variation-under-load) in those batches.

An early preparation test and the first concurrent paced replay each encountered a Vision framework error (`CRImageReaderError 1`). The candidate replay stopped after 630 logged samples. We excluded this partial run. The cause inside Vision is unknown. Build 112 now discards the failed request and allows one retry in the same helper under the original deadline. A pending newer frame prevents a live retry. Persistent errors go through the existing recovery path. The [fault fixture](../../Tests/Integration/check-ocr-startup.sh) covers transient and repeated errors separately from stopped helpers, blocked pipes and cancellation.

### Paced replay on the final build

Both optimized readers ran concurrently at 8 Hz, each after its own preflight. Each processed all 656 slots without skipping a tick. Timings here include contention from other local tests. The intervals below use the replay clock. They exclude screen capture and the original sampling phase.

| Metric | 111 | 112 |
| --- | ---: | ---: |
| Confirmed replies | 28/28 | 28/28 |
| Calls to Vision | 739 | 542 |
| Per-crop P50 / P95 / max, ms | 38.47 / 56.96 / 79.45 | 34.49 / 48.71 / 70.35 |
| Sum of crop processing time | 25.77 s | 18.00 s |
| Visible sample to confirmed line P50 / P95 / max, ms | 171.51 / 182.94 / 189.11 | 166.77 / 177.03 / 181.52 |

An independent check used 60 earlier local crops from the December 4 recording at 5 Hz. Both versions produced the same 14 events and times. Vision calls went from 67 to 63, with just two reused results. Elapsed processing rose from 2.400 to 2.416 s and P95 from 51.66 to 56.12 ms. New or rapidly changing captions can still pay for the stroke comparison.

## Playback of the 28 confirmed replies

We fed the same saved build 111 event times to each native reader at the original pace. This isolates playback from changes in OCR timing. Game mode used standard speed 1.12× and cast priority. Jason, Mandy and Bert used the Russian Silero voices Aidar, Kseniya and Eugene. The first pass started with a warm worker and empty audio cache. The second used the generated files after the test invoked the critical memory pressure handler to unload the worker. The worker launched once per build. Each run used a fresh temporary profile.

All four passes completed 28/28 lines, in order, with the expected voices, no extra plays and the expected audio source for every line. Each optimized test build mirrored the app's four speech timing fields to the test log. For the 27 timed onsets, we added the 125 ms confirmation interval to capture, queue, first PCM and scheduling times. The integer fields can lose nearly 4 ms in total. Maximum injection lateness for live playback was 22.2 ms on 111 and 3.8 ms on 112. CPU load and synthesis time varied between runs.

| Mode | Queue P50 / P95, ms | First PCM P50 / P95, ms | Visible sample to scheduling P50 / P95 / max, ms |
| --- | ---: | ---: | ---: |
| 111 warm | 2 / 556 | 43 / 126 | 242 / 748 / 907 |
| 112 warm | 1 / 498 | 25 / 58 | 207 / 712 / 744 |
| 111 cached | 1 / 441 | 2 / 4 | 177 / 620 / 673 |
| 112 cached | 1 / 438 | 0 / 3 | 177 / 610 / 674 |

These are reconstructed starts up to scheduling the first audio buffer. The test player used zero volume. The measurements exclude physical audio output, subjective clarity and console transport. We cannot attribute all changes in first PCM latency to the queue.

## Sustained dialogue

[Junction](../../Tools/voice-benchmark/scenes.tsv) sends eight lines in four seconds. Previously the reader looked at the first pending reply and total work. It can now raise the target further based on the projected start of later dialogue, accounting for the time already spent waiting, the current recording and the estimated lengths ahead of each line. Standard playback can briefly reach 1.96× at the default 1.12×. The 2× cap, gradual return to normal, cast priority, three-second expiry and completion of the current line still apply. The [queue test](../../Tests/SubtitleQueueTests.swift) includes a deterministic version of the failing burst.

For the isolated check we ran only Junction from the native scene harness with 1 ms timer tolerance, a prewarmed voice, then cached audio with any missing files prepared separately. The queue code was identical in the 112 candidate and the final build. Times below run from delivery of a confirmed event to scheduling. The matched column includes only fixture IDs played by both versions.

| Language and source | Completed 111 → 112 | Missing IDs on 111 | Median, all completed, ms | Median, matched, ms | Slowest start, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| RU live | 7 → 8 | 7 | 1,719 → 1,780 | 1,719 → 1,580 | 2,516 → 2,771 |
| EN live | 7 → 8 | 8 | 1,634 → 1,643 | 1,634 → 1,497 | 2,704 → 2,625 |
| RU cached | 7 → 8 | 8 | 1,580 → 1,634 | 1,580 → 1,454 | 2,863 → 2,560 |
| EN cached | 8 → 8 | — | 1,658 → 1,493 | 1,658 → 1,493 | 2,840 → 2,297 |

Recovering late replies increased three all-line medians. The median on shared lines fell in every comparison. Even on build 112 a reply in this burst can start more than 2.7 seconds late. The fast-exchange latency target remains open.

### Full fixture cross-check

We also ran the two versions side by side on all 23 lines per language. With Station preceding Junction, the Junction count rose from 30/32 to 32/32. Build 111 expired Russian row 8 in both modes. This time English live speech kept row 8. The different missing IDs across runs illustrate sensitivity to timing.

Both builds completed every Station line and all four priority Market lines (3, 6, 9, 10) in every pass. Of six background Market lines, both played row 1 and the final Russian cached pass also played row 7. The other background lines were suppressed with cast priority enabled. They are excluded from the Junction comparison. All 23 files per language and build passed PCM validation and individual playback with the voice worker unloaded.

## Repeat the gameplay check

Keep source crops outside the repository. Use the same video area and 8 Hz sampling grid in a temporary `frames/` subdirectory. Set `clip` to its parent. Check the visible text and indices again when sampling a new playback. The following commands build the current reader alongside the historical v1.4.0 control and run the current one. The 111 measurements above used a separate snapshot of the local pre-change sources.

```sh
out=$(mktemp -d)
bash Tests/RemotePlay/build-replay.sh "$out" v1.4.0
"$out/candidate" "$clip" remote --fps=8 > "$out/scene.jsonl"
"$out/candidate" "$clip" remote --fps=8 --paced > "$out/paced.jsonl"
SUBTITLE_TEST_VOICE_SCENES=ru SUBTITLE_TEST_LONG_STORY=1 \
  SUBTITLE_TEST_STORY="$out/scene.jsonl" bash Tests/Integration/check-dialogue-library.sh
```

The [story check](../../Tests/Integration/VoiceScenePlayback.swift) expects 28 replies in the observed speaker order. It compares completions against supplied text and needs an audio output and the Silero models. Use one identical event file for both players and inspect [speech timing logs](../../Tools/voice-benchmark/README.md#replaying-the-scenes-through-the-mac-audio-player) in completion order. For the full fixture, unset both story variables and run the same script with `SUBTITLE_TEST_VOICE_SCENES=ru` and then `en`. The `remote` argument enables image processing only. It never starts PS Remote Play.

The next checks are audible quality during acceleration, end-to-end audio onset on a shared clock, and a separate scene containing faint subtitles and rapid speaker changes. This sample is too small to establish a sub-1% miss rate.
