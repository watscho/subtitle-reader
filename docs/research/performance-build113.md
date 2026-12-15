# Build 113 playback and memory audit

December 15, 2026 · Subtitle Reader 1.7.3 (113) · `main` at `9be92ae` · Apple M5 Pro, 48 GiB · macOS 27.2.1

[Playback goals](../core-quality-plan.md) · [Previous replay](performance-build112.md) · [Follow-up on 114](performance-build114.md) · [Final comparison before 1.7.4](performance-build123.md) · [Per-occurrence measurements](performance-build113-events.csv)

## Findings

**Repeated menu text was the clearest playback defect.** In a 25-second scene, six menu announcements competed with two real replies. No continuous dialogue caption played twice in the four original excerpts. The most delayed reply spent 1.34 seconds waiting for the player. The largest startup delay happened before any frames entered the reader.

### Four Russian gameplay excerpts

| Part and source interval | Slots at 8 Hz | Visible dialogue | Completed | Extra starts | Live P50 / P95 / max, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| [1 · 12:07–12:39](https://www.youtube.com/watch?v=uWcy5yQ9wvc&t=727s) · bright backgrounds, overlapping rows | 256 | 14 | 13 | 0 | 256 / 1,544 / 1,544 |
| [2 · 44:10–44:35](https://www.youtube.com/watch?v=HGc7_joO3J0&t=2650s) · color menu over dialogue | 200 | 2 | 2 | 6 | 376 / 534 / 534 |
| [3 · 16:04–17:26](https://www.youtube.com/watch?v=xzBwLrp3IJI&t=964s) · Jason, Mandy and Bert | 656 | 28 | 28 | 0 | 209 / 703 / 767 |
| [4 · 12:17–12:39](https://www.youtube.com/watch?v=s0Q0mG750yU&t=737s) · short replies, changing speakers | 176 | 5 | 5 | 0 | 219 / 232 / 232 |
| **Total** | **1,288** | **49** | **48** | **6** | **218 / 703 / 1,544** |

The first part opened mid-caption. We counted its completion and timed the 47 other completed replies from the first visible sample through scheduling the first audio buffer. The first pass used a warm Silero worker and an empty audio cache. All 48 dialogue starts used synthesis. The six menu starts comprised two syntheses and four natural cache hits. The cache pass reused the same crops and audio files after the test invoked the critical pressure handler to unload Silero.

### Repeats, missed dialogue and voice selection

1. **Part 2, 44:10–44:35.** The same left-side menu stayed on screen. Vision alternated between `R1` and `КРАСН R1`. The player started them at confirmation slots 2, 12, 20, 36, 63 and 156, with different occurrence IDs. The first real reply waited 336 ms in the queue. [SubtitleTextSelector](../../Sources/SubtitleTextSelector.swift) admits the button as a text candidate near enough to the center. [SubtitleGate](../../Sources/SubtitleGate.swift) treats a single confirmed replacement as a new row and can forget its predecessor. Feeding the two strings and then the first again directly to the gate produced three admissions.
2. **Part 1, about 12:13.75.** The Russian caption «Все!» appeared as Latin `Bce!` for four slots. The reader chose English Silero `en_0`. The line played once. In a separate gate test, three Latin readings followed by three Cyrillic readings produced two admissions for the same visual word. The paired script change was injected. All 35 named captions in the original excerpts used the assigned voices.
3. **Part 1, about 12:26.25.** Slot 154 alone contained a short-lived caption beginning «Ну все, ну все!». Vision read it, but the gate requires at least two fresh observations. The next sample was blank. The reader played the following line. The miss preceded queue admission. This is one visible sample on our grid, with unknown exact duration in the video.

### Reproducing the extra starts

**Excluding the menu removed all six extra starts.** We took the central 382 × 120 pixels of the same 200 part 2 samples, starting at x = 314 inside the original strip. Both of Joey's replies survived, including the wrapped second row. The first queue wait fell from 336 to 2 ms. The narrower trial needed 266 Vision calls, with 44.6 ms P95 processing time and 14.1% average CPU, compared with 351 calls, 89.7 ms and 37.4% on the original. This crop fits these two replies. Longer lines in other scenes extend past its edges.

**Five blank readings can cause a real second playback.** We replayed slots 24–61 of part 3, containing one caption from Mandy. For the interruption tests we replaced four or five consecutive samples starting at 46 with blank game frames starting at 30. All other samples stayed fixed. These are controlled interruptions of a single occurrence. In ordinary video the same signal can mean that a line genuinely disappeared and returned.

| Inserted blanks | Confirmations within the 38-slot excerpt | Completed plays |
| --- | --- | ---: |
| None | 15 | 1 |
| 4 samples (500 ms) | 15 | 1 |
| 5 samples (625 ms) | 15, 28 | 2 |

The second play started 1.80 s after the first and had a new occurrence ID. [The gate](../../Sources/SubtitleGate.swift) removes a spoken row after five fresh misses. A skipped observation does not count as a fresh miss. Direct gate checks also admitted a stable line just once over 200 reads and allowed two speakers to say identical words. Globally suppressing recently spoken text would risk losing genuine replies.

### Timing and throughput

The slowest start was the second reply in part 1, at about 12:08.13. The first caption was still playing when the second appeared underneath it. The second reply took 169 ms to confirm, 1,338 ms in the queue, 30 ms to first PCM and 6 ms to schedule. With cached audio it still took 1,442 ms, including 1,251 ms in the queue.

| Stage | Warm Silero P50 / P95 / max, ms | Cache P50 / P95 / max, ms |
| --- | ---: | ---: |
| Processing one decoded crop, 1,288 slots | 41.6 / 82.2 / 103.9 | 47.6 / 79.1 / 99.2 |
| First visible slot to confirmation, 47 lines | 174.6 / 287.7 / 423.0 | 178.4 / 301.8 / 413.4 |
| Time queued, 48 lines | 1.4 / 519.9 / 1,337.5 | 1.6 / 498.2 / 1,250.9 |
| Speech request to first PCM, 48 lines | 23.3 / 52.8 / 58.9 | 0.8 / 1.2 / 1.5 |
| First PCM to scheduling, 48 lines | 5.6 / 10.4 / 90.5 | 4.1 / 9.2 / 10.6 |
| **First visible slot to scheduling, 47 lines** | **218.1 / 703.3 / 1,544.0** | **189.3 / 685.3 / 1,442.3** |

Each pass covered 161 seconds of source material. Across 1,288 slots the reader made 1,477 Vision requests. It reused 170 results. All slots finished recognition within 125 ms of their scheduled time. The menu alone needed 351 requests for 200 slots and averaged 37.4% of a logical core on the first pass. Part 3 used 565 requests for 656 slots and averaged 19.5%. Stable named dialogue benefits from reuse. The menu kept triggering second passes.

Both passes yielded the same confirmation slots, voices and spoken text, including the six unwanted starts. All 54 starts in each pass reached completion, with no queue expiry. The 54 starts used 52 occurrence IDs. In part 1, each of two expanding captions shared an ID with its continuation. The player read only the new words. A repeat counter based on shared IDs would raise two false alarms and miss the menu problem.

### Memory and CPU

| Active pass | CPU, one core = 100% | Mean footprint | Sampled peak | At last drain |
| --- | ---: | ---: | ---: | ---: |
| Reader + OCR + warm Silero | 22.7% | 848.7 MiB | 1,054.7 MiB | 808.1 MiB |
| Reader + OCR, cache after worker unload | 22.8% | 46.9 MiB | 102.2 MiB | 45.5 MiB |

At the live peak Silero accounted for 950.0 MiB, OCR for 89.0 MiB and the test reader for 15.6 MiB. OCR averaged 17.7% of one core in the first pass and 18.3% in the second. The app invoked no new worker during cached playback. The final second of a four-second wait after stopping the reader, closing OCR and unloading the worker averaged 15.9 MiB for the reader alone.

The pressure signal was injected in the test. Cache hits by themselves do not guarantee that a prewarmed worker will unload. The observed memory difference depends on the worker lifetime. These short runs cannot establish a leak rate for an extended session.

### Contention on the same 82 seconds

Five additional optimized OCR replays processed part 3 as fast as possible, each with a separate helper and full preflight. Each finished once and restarted during the test. The measured reader played part 3 at 8 Hz in a fresh process with warm Silero and empty cache.

| Metric for the measured reader | Part 3 in the first pass | Part 3 with five additional readers |
| --- | ---: | ---: |
| Slots processed / lines completed | 656 / 28 | 656 / 28 |
| Per-crop P50 / P95 / max, ms | 37.5 / 60.1 / 85.4 | 51.7 / 70.2 / 142.8 |
| Visible sample to confirmation P50 / P95 / max, ms | 168.5 / 187.8 / 189.8 | 181.9 / 190.0 / 193.9 |
| Visible sample to scheduling P50 / P95 / max, ms | 208.9 / 703.3 / 766.7 | 222.0 / 728.6 / 781.1 |
| CPU, one core = 100% | 19.5% | 13.7% |
| Mean / sampled peak / last drain, MiB | 842.8 / 929.2 / 878.2 | 1,008.8 / 1,108.4 / 932.6 |

Slots 354 and 361 exceeded the 125 ms interval under contention. Both were inside the same long caption. The replay caught up and retained the same confirmation slots, text, voices and order. No extra play or expiry occurred. At the peak, Silero used 1,006.0 MiB, OCR 85.0 MiB and the reader 17.5 MiB. The final second after shutdown averaged 17.2 MiB. The five load generators are excluded from these CPU and memory figures. Lower CPU time in the measured processes coincided with longer wall times. The baseline had already played parts 1 and 2. Different process histories prevent attributing the entire memory difference to contention.

### Sustained synthesis without the player

The [worker benchmark](../../Tools/voice-benchmark/measure.py) sent the 23 Russian fixture lines back to back, ten cycles through Silero and one through VoxCPM2. Each worker ran alone with the scripts from the packaged app. The table gives the OS lifetime peak for each worker, including startup. First PCM timing excludes the first request and covers synthesis only.

| Worker | Requests | Ready after | Warm first PCM P50 / P95, ms | Peak MiB | Last request MiB | After 5 s idle, MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Silero | 230 | 3.10 s | 21.2 / 29.3 | 955.0 | 955.0 | 955.0 |
| VoxCPM2 | 23 | 3.35 s | 486.6 / 728.3 | 3,776.2 | 3,141.7 | 2,884.7 |

Silero used 942.2 MiB at request 23 and 955.0 MiB at each cycle boundary from 46 to 230. We saw no continued growth at those checkpoints. One VoxCPM2 cycle gives a peak and an idle sample only. Silero logged a missing NumPy warning and VoxCPM2 logged a model configuration warning. All 253 requests returned nonempty PCM. We did not evaluate sound quality.

```sh
out=$(mktemp -d)
python3 -B Tools/voice-benchmark/measure.py "$out" silero --cycles 10 --stop-gib 4 --idle-seconds 5
python3 -B Tools/voice-benchmark/measure.py "$out" voxcpm2 --cycles 1 --stop-gib 8 --idle-seconds 5
```

### Startup

The first ten-second pilot waited **45.43 s** for recognition preparation while other test work was active. A process sample during the wait showed the preparation queue blocked reading the OCR response. The first helper answered within its 60-second deadline. On the subsequent four-scene run the same preparation took **140 ms** and both the recognizer and Silero were ready at **3.35 s**. This delay is outside all playback percentiles. The sample locates the wait on the reader side. It does not identify what delayed the helper. [Earlier startup observations](performance-build109.md)

## Recommended next checks

1. Use the part 2 menu as a regression case for [text selection](../../Sources/SubtitleTextSelector.swift). Require both of Joey's lines at full width with no extra speech. Cover a button next to a wrapped second row, short genuine lines and objectives. Keep the narrower crop as a scene-specific workaround.
2. Separate a recognition dropout from a clearly empty subtitle area before extending [duplicate suppression](../../Sources/SubtitleGate.swift). Check that a new speaker and a genuine reappearance still play. Add Latin/Cyrillic lookalikes to the short-word tests.
3. Measure several cold launches with helper-side timing for startup and first recognition. The long wait occurred only once here. Test queue changes against the overlapping part 1 captions and check the previous line's ending by ear.

## Test method and limits

- Recorded the visible game strip in a separate muted Chrome session at 1080p with YouTube captions off. At a rendered 1726 × 971, the crop was 1010 × 120 at (358, 790). The commentary and YouTube transcript were excluded. Only temporary local crops were used. Long playback stopped early, so part 3 combined overlapping samples starting at 964, 1000 and 1024 seconds. Part 4 used overlapping samples starting at 731 and 737 seconds.
- For each 125 ms slot we selected the closest midpoint between player timestamps bracketing a screenshot. Parts 1–4 had 233, 200, 653 and 176 distinct source screenshots. Maximum absolute offsets were 116, 45, 90 and 42 ms respectively. Duplicate source samples can affect the two-frame confirmation rule. Latencies use the replay grid. We visually reviewed changes and checked the frames either side of each labeled onset. Recheck labels on a fresh capture. Part 3 overlaps the build 112 fixture and has a different sampling phase.
- Used the packaged `ReaderOCR` and an optimized temporary ReaderCore copy with timestamp logging at first buffer, completion and expiry. The harness used the pixel decoder from [Replay.swift](../../Tests/RemotePlay/Replay.swift) and isolated profile and player setup from [VoiceScenePlayback.swift](../../Tests/Integration/VoiceScenePlayback.swift). It warmed Vision with `prepareRecognition`, reset recognition history and the gate between scenes, replayed images on a monotonic clock, and delivered visibility changes, confirmations and corrections to `Reader.receive`. Each scene drained before the next. Volume was zero. Game mode used Remote Play image processing, cast priority and 1.12× base speed. Aidar read Jason, Brian and unnamed Russian text, Kseniya read Mandy, and Eugene read Bert, Cal and Joey. The test used local Silero and its generated PCM cache. It did not load the full dubbed catalogue.
- Counted starts and completions by occurrence ID and compared their ordered text after whitespace normalization. Reviewed the mapping back to visible occurrences, including changes of ID while text stayed on screen. A fresh ID alone cannot distinguish a duplicate from a new line. Percentiles use the ordinary median and nearest-rank P95. The end point was the player's first scheduled buffer. Display sampling delay, live ScreenCaptureKit behavior, console transport, device output and perceived intelligibility remain unmeasured.
- Sampled macOS `proc_pid_rusage` at roughly 100 ms intervals, using the physical footprint metric from [the voice benchmark](../../Tools/voice-benchmark/footprint.c). Summed simultaneous samples for the test reader, its OCR helper and Silero when loaded. CPU is the change in process CPU time over elapsed time, with one fully occupied logical core equal to 100%. Browser, other readers, external system services and the desktop UI are excluded. Sampled peaks can miss short allocations.

### Checking the data

The [event CSV](performance-build113-events.csv) contains one row per completed play or missed line. The four original clips are `main`, the menu crop and interruption experiments are `control`, and the contention replay is `load`. The pass column names the test phase. The route column records whether the individual start used synthesis or a file. Each scene has local, zero-based frame slots and one-based line numbers. The occurrence column replaces the original IDs with local sequence numbers and preserves shared IDs.

For a timed dialogue start, add recognition, enqueue, queue, first PCM and scheduling milliseconds to obtain the total, allowing for rounding. The last column measures time from scheduling to the completion callback. A timestamp for the onset is unavailable for menu labels and the first partially visible line has no total. Filter `main` by pass and use nonempty totals to reproduce the latency percentiles. The 47 timed starts include the wrong-language playback.

To repeat the OCR portion, keep crops outside the repository in `$clip/frames` with zero-padded filenames. Use the following from the project root. This standalone check preflights the full clip and omits concurrent speech, so compare the reported events and sampling slots separately from startup and playback times.

```sh
out=$(mktemp -d)
bash Tests/RemotePlay/build-replay.sh "$out" v1.4.0
"$out/candidate" "$clip" remote --fps=8 --paced > "$out/replay.jsonl"
```

The full playback audit used a temporary instrumented test executable. The CSV retains timing evidence without video, transcripts, user profiles or audio. The targeted Swift suites passed for the subtitle gate, queue, replay, text selection, Remote Play frame history, pressure notifications, pressure during synthesis and worker lifetime. Four Python replay scoring tests passed.
