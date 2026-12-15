# Time from subtitle appearance to speech in GTA

These early tests used recorded gameplay and local windows. For the shipped capture rates, see [PS Remote Play OCR](remote-play-ocr.md#how-recognition-works). For the final development comparison ahead of 1.7.4, see [four-excerpt speech timings](research/performance-build123.md#main-comparison). Those timings end at buffer scheduling.

## Window capture with speech at 5 and 8 Hz

A test window replayed 400 frames at 20 Hz from another part of the chase with Lucia and Halifax (03:30–03:50). Once the test build showed **Ready** on an M5 Pro, it captured the window through ScreenCaptureKit, recognized the subtitles, and read them aloud with VoiceDesign 1.7B at 1.25× and zero volume. Each run started with a fresh process, an empty queue and a separate temporary profile. The runs used 5, 8, 8 and 5 Hz, in that order. The experiment varied the capture stream’s minimum frame interval and the OCR timer interval. Timer tolerance was 20 ms at both rates.

| Metric per run | 5 Hz, first | 8 Hz, first | 8 Hz, second | 5 Hz, second |
| --- | ---: | ---: | ---: | ---: |
| Median time to text confirmation, ms | 356 | 283 | 275 | 530 |
| Median time to first buffer at the player, ms | 516 | 433 | 427 | 665 |
| Maximum time to first buffer, ms | 631 | 483 | 518 | 776 |
| Lines delivered / visible in recording | 5 / 5 | 5 / 5 | 5 / 5 | 5 / 5 |
| Test process CPU during replay, 100% = one core | 25.8% | 23.9% | 24.4% | 19.2% |

All four runs preserved the text, speaker name and order of every line. The window displayed every frame, and the queue and player were empty at the end of each run. To reproduce the scene, extract 20 seconds from the original MOV with `-ss 210` before the input and the filter `fps=20:start_time=0:round=up,crop=2480:400:560:1680`. The five lines first appeared at zero-based frame indices 32, 121, 157, 184 and 320. Timing started when the window actually displayed each line’s first frame and ended when the player scheduled its first audio buffer. The maximum frame display delay relative to the schedule ranged from 20 to 49 ms across runs.

The CPU figure covers drawing the test window, capturing it and running Reader in one process. The separate voice process and total Mac load are outside that measurement. Testing networked PS Remote Play and physical speaker output requires a separate in-game check. Local build 33.8 was prepared for that check and captures at 8 Hz when reading with the Remote Play profile.

## Capture at 5 and 8 Hz on the chase recording

On December 2, we tested whether sampling more often could start speech sooner. After the main OCR comparison, we used a separate copy of the source at `4d9963b`. On the 00:24–00:44 segment, we independently marked the first appearance of each of 11 lines at 25 ms intervals. Both rates use these reference times. The earlier measurement below used its own 5 Hz sampling grid and a different capture region.

| Metric on M5 Pro | 5 Hz, two runs | 8 Hz, two runs |
| --- | ---: | ---: |
| Appearance → OCR confirmation, median | 377 / 378 ms | 224 / 217 ms |
| Appearance → first buffer at player, median | 549 / 544 ms | 402 / 405 ms |
| Same, Lucia and Jason only, median | 494 / 510 ms | 402 / 405 ms |
| Longest time from appearance to player | 1969 / 1997 ms | 2006 / 2009 ms |
| Test process CPU during OCR, 100% = one core | 17.4 / 24.9% | 31.7 / 33.8% |
| Frames processed per run | 100 of 100 | 160 of 160 |
| Lines delivered to player per run | 11 of 11 | 11 of 11 |

All four runs delivered every line in the original order, with the correct speaker names and no duplicates. At 5 Hz, OCR read the comma after “Джей” (Jay) in the first line as a period. At 8 Hz it retained the comma. The final passerby’s line still took about two seconds. On a second segment, 02:22.0–02:25.2, both rates confirmed the tourist’s line and Lucia’s reply at the chosen sampling phase.

To reproduce the runs, use FFmpeg with `-ss 24` before the input, `-t 20`, the filter `fps=H:start_time=0:round=up,crop=2480:400:560:1680` and zero-based frame numbering. Set H to 5 or 8. On the common reference at H = 40, the first visible frames are 75, 139, 171, 369, 379, 441, 504, 564, 633, 711 and 743. In a separate copy of Replay.swift, we set the timestamp, warm-up and scheduling rates to H and the stale-frame threshold to 1/H. Both rates used the Remote Play mode available at the time and its standard confirmation logic. After OCR warm-up, we ran each pass with `--paced`. The first 5 Hz run produced an empty log, so we excluded it and repeated the control. We replayed the four complete logs in the order 5, 8, 8, 5 Hz, with the same two warmed-up VoiceDesign voices at 1.25× and an empty queue before the scene.

CPU usage covers PNG decoding and frame processing in the test harness. A separate pass timed audio up to buffer delivery to the player. A release decision requires a measurement on another scene with window capture and speech running together.

## Phone call and passersby, December 2, 2026

On a Mac with an M5 Pro and 48 GB of memory, we tested 00:24–00:44 of the 13:35:20 GTA recording from PS Remote Play. The 1.4.0 Remote Play harness received 100 frames without additional compression. The standard audio harness then replayed the same confirmed events twice at their original intervals. Each replay started with an empty queue. Both used two warmed-up Russian VoiceDesign 1.7B voices, Game mode with character priority, 1.25× speed and zero volume.

| Stage | Run 1, P50 / P95, ms | Run 2, P50 / P95, ms |
| --- | ---: | ---: |
| First visible frame → line queued | 258 / 271 | 258 / 271 |
| Queue wait before voice request | 0 / 1590 | 0 / 1593 |
| Voice request → first PCM | 125 / 186 | 127 / 199 |
| First PCM → delivery to player | 7 / 11 | 7 / 10 |
| First visible frame → delivery to player | **402 / 1978** | **411 / 2016** |
| Lines visible / confirmed / delivered to player | 11 / 11 / 11 | 11 / 11 / 11 |

Eight of the eleven lines obtained a voice immediately in both runs. The final passerby’s “Боже ты мой!” (“Oh my God!”) spent 1.59 s in the queue both times, following Lucia’s “Серьезно? Ты чего такой шустрый? Ох...”. When testing optimizations, compare foreground and background speech separately and count every missed line. The line with the longest delay in this scene belongs to a passerby.

**Reproduction.** Extract frames from the original 3600 × 2338 MOV using the commands below. We checked the first appearance visually on those frames. The zero-based indices in line order are 9, 17, 21, 46, 47, 55, 63, 70, 79, 89 and 93. The events from frames 47 and 48 correspond to two characters whose lines are visible at the same time. After the run, pass the resulting JSONL to AudioReplay.swift twice. For each audio log entry, subtract the corresponding first-visible frame index divided by five from `scheduled`. We used nearest-rank P50 and P95. With 11 lines, P95 equals the maximum. [AudioReplay.swift](../Tests/RemotePlay/AudioReplay.swift)

```sh
mkdir -p "$work/clip/frames"
ffmpeg -v error -ss 24 -i "$movie" -t 20 -vf 'fps=5,crop=2500:270:550:1860' \
    -threads 2 -start_number 0 "$work/clip/frames/%04d.png"
bash Tests/RemotePlay/build-replay.sh "$work/bin" v1.4.0
"$work/bin/v140" "$work/clip" remote --paced > "$work/ocr.jsonl"
```

OCR and audio ran separately. The start times use a 200 ms sampling grid. This series excludes live window capture, contention between Vision and the voice model, and physical audio output. All 100 frames met the harness schedule without skips. Vision took 42 ms at the median and 56 ms at P95. The single OCR run leaves run-to-run variation unmeasured.

## Comparison after 1.4.0

We captured a test window showing the same original pre-concert scene six times at 5 Hz, starting after **Ready**. Each run used a separate process, VoiceDesign 1.7B at 1.25× and zero volume. Timing started when the window displayed a line and ended at the first PCM buffer. With an empty queue, the first line reached PCM in 669–684 ms. All six runs read 7/7 lines with the correct names and no duplicates.

| Mode | First run P50 / P95, ms | Second run P50 / P95, ms |
| --- | ---: | ---: |
| Standard 1.4.0 | 2825 / 3295 | 2983 / 3936 |
| Remote Play 1.4.0 | 2824 / 3252 | 2736 / 3168 |
| Experimental Remote Play | 2774 / 3197 | 2762 / 3178 |

The second series ran the modes in reverse order. Latency includes waiting for earlier lines and synthesizing speech. With seven lines, P95 equals the maximum. The 3200 × 340 region exceeded the one-megapixel frame-fusion limit, so this series tested capture, queueing and audio through the standard processing path. [OCR results on degraded input](remote-play-ocr.md)

## One scene with the same queue

Seven Russian lines appear over 11.2 s in the pre-concert scene. We marked the first visible frame of each line. Warmed-up male and female VoiceDesign 1.7B voices read at 1.25× with Game mode pause handling. Playback volume was zero. Every run started with an empty queue and foreground priority enabled.

We fed events into the game queue at the times when version 1.3.0 or the updated OCR confirmed them during a 5 Hz run. The local model, audio engine and scheduling of real buffers took over from there. Timing began with the subtitle’s appearance in the recording. For the very first line this was the first available frame. The endpoints were receipt of the first PCM from the model or delivery of the first buffer to the player. Physical speaker output is outside these measurements.

| Input | OCR | Lines delivered to player | First line, empty queue, ms to delivery | Median / P95 to first PCM, ms | Median / P95 to player, ms |
| --- | --- | ---: | ---: | ---: | ---: |
| Original recording | 1.3.0 | 7/7 | 413 | 2559 / 3232 | 2568 / 3240 |
| Original recording | PS Remote Play | 7/7 | 399 | 2474 / 2920 | 2479 / 2927 |
| Recompressed recording | 1.3.0 | 7/7 | 385 | 2470 / 2901 | 2476 / 2903 |
| Recompressed recording | PS Remote Play | 7/7 | 387 | 2461 / 2900 | 2468 / 2905 |

**Queueing accounted for most of the delay in rapid dialogue.** After confirmation, the median wait for a voice to become free was 1.96–1.98 s. The median time from the synthesis request to first PCM was 129–137 ms. The difference between two individual runs includes variation in synthesis and in the durations of preceding lines. With seven lines, P95 equals the maximum measurement.

## Concurrent window capture and speech

We replayed the same scene in a separate macOS window. ScreenCaptureKit captured it, Reader cropped the subtitle region, and VoiceDesign read the accepted lines concurrently. The window displayed all 56 frames over 11.2 s. The largest delay relative to the frame display schedule was 13 ms. This setup replayed a recording through actual window capture and excluded the network stream from the console.

In the first paired run, the test build’s standard mode delivered 5 of 7 lines to the player. PS Remote Play mode delivered 1 of 7. Every accepted line received an audio buffer. The misses occurred before lines entered the queue. We warmed up the voices and gave Vision a separate pass over the source images before starting capture.

In the repeat test, PS Remote Play ran first. For each mode, the same window showed the scene three times under continuous capture. The queue drained before each replay. All six replays confirmed seven lines with the correct names. The table measures time from subtitle appearance to delivery of the first buffer to the player. The median and P95 cover only lines that reached audio.

| Mode | Replay | Confirmed / delivered to player | First line, s | Median / P95, s |
| --- | ---: | ---: | ---: | ---: |
| PS Remote Play | 1 | 7 / 6 | 3.17 | 4.13 / 5.58 |
| PS Remote Play | 2 | 7 / 7 | 0.56 | 2.53 / 2.97 |
| PS Remote Play | 3 | 7 / 7 | 0.42 | 2.46 / 2.98 |
| Standard | 1 | 7 / 5 | 3.92 | 3.92 / 6.12 |
| Standard | 2 | 7 / 7 | 0.55 | 2.63 / 3.21 |
| Standard | 3 | 7 / 7 | 0.59 | 2.73 / 3.13 |

During the repeat test, individual Vision cycles took up to 154 ms, and the oldest frame was 268 ms old when processing finished. Reader discarded zero results for age or a change in geometry. The long recognition pause in the first paired run did not recur. Its cause remains open. The first replay in each mode also showed a delay after text confirmation. Subsequent replays under continuous capture were more consistent.

## First launch in build 22

Each run started a fresh Reader process and a local VoiceDesign 1.7B process. The test window began the scene when Reader reported that capture had started. Speech ran at 1.25× and zero volume. “Time to capture” includes source, OCR and model preparation. The final column measures from the appearance of the first subtitle in the recording to delivery of its audio buffer to the player.

| Build and scenario | Confirmed / delivered to player | Time to capture, s | First subtitle to audio, s |
| --- | ---: | ---: | ---: |
| 21, first cold run without a separate voice warm-up | 7 / 5 | 0.15 | 4.99 |
| 21, first Vision request delayed by 10 s | 1 / 1 | 0.13 | — |
| 22, cold PS Remote Play run | 7 / 7 | 3.12 | 0.78 |
| 22, repeat cold PS Remote Play run | 7 / 7 | 3.03 | 0.68 |
| 22, cold PS Remote Play run on recompressed recording | 7 / 7 | 2.93 | 0.72 |
| 22, first Vision request delayed by 10 s | 7 / 7 | 10.29 | 0.78 |
| 22, cold run with OCR enhancement off | 7 / 7 | 2.69 | 0.76 |

In the build 21 control, capture kept delivering fresh frames while the first Vision request took more than 10 seconds. Reader keeps only the most recent pending frame. By the time Vision returned, the intermediate lines had left the screen, and only the last line reached speech. The artificial delay reproduced the symptom. The underlying system cause of the delay in the original run is unknown.

In a separate build 21 run, Vision confirmed all seven lines while the voice process was still loading. The first buffer took nearly five seconds, and the queue dropped two late lines. Build 22 runs Vision on a short sample containing both alphabets before capture starts. The queue receives the first lines from the game after the selected voices have had time to warm up. The voice wait is capped at 12 seconds. The macOS log records long Vision requests under `OCRTiming`.

## Warm-up at launch in build 23

When the app opens, it starts the selected voice processes and prepares Vision with a sample image the size of the subtitle region. For each test, we launched fresh Reader and VoiceDesign processes and started showing the scene after capture began. Clicking **Start** began screen capture and speech. Each run showed the same 56 frames with VoiceDesign at 1.25× and zero volume.

| Scenario | Launch to Start click, s | Start click to capture, s | First line to audio, s | Lines delivered to player |
| --- | ---: | ---: | ---: | ---: |
| Click after background warm-up | 3.44 | 0.15 | 0.71 | 7/7 |
| Click immediately after launch | 0.02 | 2.51 | 0.72 | 7/7 |
| First Vision request delayed by 5 s, click after warm-up | 5.17 | 0.14 | 0.77 | 7/7 |
| Window resized after warm-up | 3.02 | 0.17 | 0.79 | 7/7 |

If the window or its scale changes, the app checks the source and prepares OCR for the new size if needed. If you click **Start** during warm-up, the remaining preparation completes before capture begins.

## Ready indicator

We tested two cold launches of build 24 with the same window replay. The **Ready** state waited for both OCR and the selected voice processes.

| Scenario | Launch to Start click, s | Start click to capture, s | Lines delivered to player |
| --- | ---: | ---: | ---: |
| Click after Ready | 4.17 | 0.13 | 7/7 |
| Click immediately after launch | 0.02 | 2.44 | 7/7 |

These two runs covered one scene. Times may differ on another Mac or with other models.

[Queue and speech replay](../Tests/RemotePlay/AudioReplay.swift) · [Metric calculation](../Tests/RemotePlay/score_audio.py) · [Annotating your recordings and comparing OCR](remote-play-ocr.md#reproducing-the-tests)
