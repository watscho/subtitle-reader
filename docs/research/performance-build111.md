# Build 111 gameplay replay and playback timing

December 13, 2026 · Subtitle Reader 1.7.2 · Apple M5 Pro, 48 GiB · macOS 27.2.1

**Both builds finished all 11 replies in the recorded scene.** The slowest start with warm Silero fell from 1.96 to 1.48 seconds. The biggest remaining problem is a sustained burst of dialogue. In a separate eight-line test, live speech still missed one reply in each language.

[Quality plan and proposed targets](../core-quality-plan.md) · [Previous measurements](performance-build110.md)

## Recorded gameplay

We used [Kuplinov's GTA 6 Part 03, approximately 16:36–16:58](https://www.youtube.com/watch?v=xzBwLrp3IJI&t=996s). The game shows Russian dialogue with Mandy and Jason's names. YouTube captions were off. Only the visible subtitle strip went into recognition. The host's voice and the video transcript were excluded. PS Remote Play stayed closed.

The player rendered the video at 1726 × 971. We sampled a 1010 × 120 strip starting 358 pixels from the left and 790 pixels from the top of the picture. From the browser captures we selected the nearest strip to each 125 ms tick, giving 182 samples over about 22.6 seconds. The resulting timeline has 125 ms resolution. The first subtitle was already visible at the start.

The [Vision replay](../../Tests/RemotePlay/Replay.swift) preflighted the crops, reset its history, then ran the game's recognition profile and subtitle gate. We compared the emitted lines with the visible text, including the wrapped two-row line. Five runs at 8 Hz produced the same 11 events at the same sample times, with 11 correct names and no extra or repeated events. Two raw readings changed punctuation or the label without triggering another playback.

| Measurement | Median | P95 |
| --- | ---: | ---: |
| Warm recognition and confirmation logic per crop, 182 samples | 35 ms | 50 ms |
| First visible sample to confirmed event, 10 known onsets | 158 ms | 166 ms |

All 182 timed crops finished within 125 ms in the first replay. Each confirmed line arrived on the second sample. The first visible sample indices were `0, 14, 24, 38, 51, 66, 74, 90, 141, 164, 174`. We excluded the first line from onset timings and kept it in playback so that the next reply really had to wait.

### Timing variation under load

| Run, 182 crops each | Median, ms | P95, ms | Max, ms | Over 125 ms |
| --- | ---: | ---: | ---: | ---: |
| First offline replay used for the paired audio test | 35 | 50 | 66 | 0 |
| Integration fixture replay | 38 | 47 | 62 | 0 |
| Standalone command during concurrent development checks | 69 | 177 | 468 | 17 |
| Real-time paced replay | 59 | 78 | 112 | 0 |
| Standalone command repeated | 33 | 48 | 68 | 0 |

The paced run processed all 182 samples. Median first visible sample to confirmation was 192 ms, with a maximum of 207 ms across ten known starts. The slow offline run illustrates a risk to short captions. Its cause remains open. To model the impact, we advanced a single worker by each measured processing time and skipped samples already a full interval late. Passing the remaining raw readings through the gate dropped frames 76, 78, 83 and 85 and preserved every confirmed line. This simulation reuses earlier Vision results and cannot reproduce how a different input history would affect Vision.

### Same events through both players

The local 110 and 111 source snapshots used optimized ReaderCore builds with identical timing instrumentation, isolated profiles, Game mode, cast priority, standard 1.12× speed and zero volume. Jason used Aidar and Mandy used Kseniya. We fed both readers the first replay's confirmed events at their recorded readiness times. Each run started with Silero ready and an empty audio cache, then replayed the saved recordings with synthesis disabled through the critical pressure handler. There was no system-wide pressure test.

We ran 111 then 110, followed by 110 then 111. Each build completed all 11 lines in order with the expected voice and route in all four passes. The table pools two runs of the same ten measurable onsets per cell. P95 uses the nearest rank. These are repeated measurements of one short scene.

| From first sampled appearance to first scheduled audio buffer | Median 110 → 111 | P95 110 → 111 | Maximum 110 → 111 |
| --- | ---: | ---: | ---: |
| Warm synthesis | 227 → 214.5 ms | 1,940 → 1,476 ms | 1,964 → 1,481 ms |
| Cached recording | 176 → 172 ms | 1,794 → 1,388 ms | 1,799 → 1,403 ms |

The longest wait occurred on Jason's first short answer, behind Mandy's opening line. Its maximum time in the queue fell from 1,775 to 1,307 ms with synthesis and from 1,641 to 1,238 ms with recorded audio. The next short question started after 850–866 ms with synthesis, down from 1,469–1,481 ms. For most other lines the queue was nearly empty.

| Median stage, ms | Warm 110 → 111 | Cached 110 → 111 |
| --- | ---: | ---: |
| Confirming sample to enqueue, including replay delivery | 34 → 34.5 | 34.5 → 34 |
| Queue to request | 2.5 → 2.5 | 2.5 → 2.5 |
| Request to first PCM | 27 → 26 | 1 → 1 |
| First PCM to scheduling | 4 → 4 | 4 → 5.5 |

For each line we added the 125 ms confirmation interval to the four integer-millisecond fields in the app's SpeechTiming log. Rounding can remove less than 4 ms in total. Medians of individual stages do not add up to the median of totals. A pilot with default timer tolerance delivered some events hundreds of milliseconds late. We excluded it and set a 1 ms tolerance for the paired runs. The largest measured delivery slip was 5.1 ms.

The replay excludes live display capture, network or console latency and the audio output device. It checks completion at the player. Measuring audible onset, intelligibility, loudness and naturalness requires a separate output recording and listening pass. This test cannot establish a performance advantage over LiveDub.

## Why the queue changed

[Game pacing](../../Sources/SubtitleQueue.swift) now considers how long the first eligible reply has waited plus the remaining time in the current line at the selected speed. Once that projection exceeds 800 ms, a short answer can influence the gradual speed increase even with little text queued. Background-only queues still leave a foreground line alone when cast priority is enabled. The 50% boost limit, 2× cap and three-second waiting deadline remain in place.

[Playback](../../Sources/SubtitleVoice.swift) uses the verified PCM or decoded AAC duration, or the duration actually written when a live recording finishes. The player still buffers at most three packets ahead. Before this change, a four-second recording paired with a short text estimate could appear almost finished after the first few buffers. A regression test now checks both underestimation and overestimation.

## Bilingual stress test

We ran the [23-line fixture](../../Tools/voice-benchmark/scenes.tsv) through the native reader once per language and build. The figures start at injection of recognized text and end at scheduling. These runs used the original fixture timer on both builds, before tightening timer tolerance for future tests. Compare the same rows as well as total completions.

| Junction, eight lines in four seconds | Completed 110 → 111 | Median queue, ms | Median to scheduling, ms | Median on shared rows, ms |
| --- | ---: | ---: | ---: | ---: |
| RU live | 7 → 7 | 1,724 → 1,621 | 1,767 → 1,645 | 1,608.5 → 1,483.5 |
| EN live | 7 → 7 | 1,581 → 1,521 | 1,626 → 1,565 | 1,626 → 1,565 |
| RU cached | 7 → 7 | 1,664 → 1,582 | 1,672 → 1,592 | 1,672 → 1,592 |
| EN cached | 8 → 8 | 1,677.5 → 1,620.5 | 1,681.5 → 1,626.5 | 1,681.5 → 1,626.5 |

RU live switched from missing row 7 to missing row 8, leaving six shared rows. Its slowest scheduled start rose from 2,539 to 2,992 ms. EN live and RU cached both missed row 8 in each build. The burst still exceeds the proposed latency and missed-line targets. Investigate the last two replies before changing the deadline or the speed cap.

All five Station lines and all four foreground Market lines finished in each test. Market played one of six background lines in each case. The live Market median moved from 564 to 514 ms in Russian and from 1,039 to 1,057 ms in English. The cached medians moved from 456 to 429 ms and from 925 to 914 ms respectively. All 23 recordings also finished individually in each language without launching a worker. Isolated medians stayed at 9 ms in Russian and 7 ms in English.

## First recording in a large folder

The first natural cache lookup used to wait for enumeration of the entire folder. [The coordinator](../../Sources/DialogueAudioSynthesis.swift) now resolves that request first. A separate utility queue [scans filenames incrementally](../../Sources/DialogueAudioFile.swift) and checks locks and file identity before deleting an abandoned partial write.

We created 119,626 empty placeholder filenames and one valid 100 ms PCM recording in a temporary folder. Each of five fresh coordinators requested that recording twice with no voice process. We measured the time from requesting speech to delivery of the first PCM chunk and checked removal of a fresh abandoned write before the next trial.

| Measurement | 110 | 111 |
| --- | ---: | ---: |
| First lookup median, five coordinators | 225.59 ms | 0.13 ms |
| Repeat lookup median | 0.16 ms | 0.08 ms |
| Peak process footprint in two additional runs, MiB | 117.77–117.81 | 2.84–3.02 |

The separate footprint checks used `/usr/bin/time -l` in both build orders and included cleanup. This small test process measures the directory scan with warm filesystem caches. It excludes the app UI, models, actual catalogue contents, explicit library selection and audio scheduling. It provides no estimate of long-session memory growth.

## Repeat the gameplay check

Use the same scene with in-game labels and YouTube captions off. Keep only temporary, sequential zero-padded image crops in a local `frames/` subdirectory at 8 Hz. Start with Mandy's first line already visible and end just after her final short reply. Inspect visible text and onsets again if the crop, source timing or frame count changes. Keep the images and transcript out of Git.

From the repository root, set `clip` to the directory containing `frames/`. The reader needs an audio output and the bilingual Silero pack for the last command.

```sh
out=$(mktemp -d)
bash Tests/RemotePlay/build-replay.sh "$out" v1.4.0
"$out/candidate" "$clip" remote --fps=8 > "$out/scene.jsonl"
"$out/candidate" "$clip" remote --fps=8 --paced > "$out/paced.jsonl"
SUBTITLE_TEST_VOICE_SCENES=ru SUBTITLE_TEST_STORY="$out/scene.jsonl" \
  bash Tests/Integration/check-dialogue-library.sh
```

The `remote` argument selects the existing image preprocessing and confirmation rules. It never opens a console client. Omitting `--fps` preserves the 5 Hz timeline of older recordings. The [story check](../../Tests/Integration/VoiceScenePlayback.swift) expects the 11 confirmed lines of this scene, checks the completion order and counts launches. Verify content independently against the frames. Use the [SpeechTiming log instructions](../../Tools/voice-benchmark/README.md#replaying-the-scenes-through-the-mac-audio-player) to inspect the player events for the printed process ID. The standard 23-line parser expects the bilingual fixture, so match the story rows in completion order instead.
