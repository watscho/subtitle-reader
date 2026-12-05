# PS Remote Play OCR evaluation

Each game profile saves its own Remote Play setting. The reader uses standard OCR on first launch. Remote Play mode is experimental. It helped with some heavily compressed passages in the test recordings. Accuracy on short lines still depends on text height and whether the capture region includes the entire subtitle.

## How recognition works

The first Apple Vision request uses the original pixels from the selected region. Build 96 uses the explicit English and Russian recognition languages with automatic language detection disabled. Vision still performs accurate recognition and language correction locally. A parsed speaker label keeps the current reading direction even when a short utterance scores poorly. The reader measures the sharpness of visible strokes and changes in brightness at block boundaries. It compares two consecutive observations and enables processing when the degradation persists. It keeps up to three sparse edge maps, timestamps and OCR results. ScreenCaptureKit owns the frame buffers and releases them as processing progresses. A change in capture geometry, a stopped stream or a new session clears the history. Under load, a newer frame can replace a pending one.

One additional request can check a mirrored orientation, the script of a short line or an image with a gentle tone curve. Remote Play mode allows at most two Vision requests per source frame. The reader skips the retry if a newer frame arrives or if 115 ms have elapsed since processing began. The 115 ms limit applies to starting a retry within the 200 ms capture interval. An individual Vision request can take longer than the entire interval.

The reader compares line positions, Vision confidence, speaker labels, objective text and agreement with the previous fresh line. It uses Vision's normalized coordinates to measure the objective color and the proportion of bright pixels in the original region. The two passes count as one observation for confirmation. A normal line needs two independently captured frames. Remote Play also accepts a two-row speaker caption when a single high-confidence full reading is immediately preceded and followed by its identical normalized lower row alone. Each observation must have confidence of at least 0.8 and the lower row must contain at least 16 letters or digits. A sequence in which every confidence score is below 0.5 needs three. The existing additional checks apply when the language changes. Short words without a speaker label or punctuation must match letter for letter. This prevents two different fragments of a fading-in objective from being confirmed as a separate line.

## Recovery after a stalled request

In a silent PS Remote Play session on build 78, a process sample showed the live Vision text detector waiting on a semaphore in Apple's TextRecognition framework. The preparation request was waiting for detector capacity in the same process. Neither call had a deadline. Restarting the stream could leave the old request in flight, and starting a new session could wait indefinitely for preparation. The sample does not identify what triggered the semaphore wait inside macOS.

Build 80 sends the selected BGRA crop through private pipes to a local helper, `ReaderOCR`. It returns text, bounds and confidence scores. The app retains capture, subtitle confirmation, session history and the speech queue. A separate timer kills an unresponsive helper after five seconds for a warmed request or sixty seconds for its first request, which can include model compilation. The deadline covers both writing the crop and receiving the result. Quiet scenes with no pending OCR request do not trigger a timeout.

After a failed live request the reader discards incomplete observations, then retries the latest available frame. Repeated failures space retries at one, two, four and up to eight seconds. Successful recognition clears the delay. If preparation times out, live capture starts with a fresh helper. Pressing Stop closes the active helper and cancels unfinished preparation. Missing helper binaries and unsupported recognition languages are reported as setup errors. Loss of screen recording permission and a stopped screen capture stream still require separate attention.

The replay tool’s per-frame wall time includes IPC and Vision execution. Its historical CPU field measures the parent process only and omits helper CPU on build 80.

The opt-in native window test (`SUBTITLE_TEST_LIVE_PREVIEW=1 bash Tests/Integration/check-dialogue-library.sh`) freezes the test reader's OCR process with SIGSTOP while capture is active. It checks that the process disappears, the same reader continues capturing and the next fixture subtitle completes playback in English and Russian.

## December 4 recording at 22:05:45

The main failure was a long wait in Apple Vision during overlapping dialogue. A second failure involved a short subtitle that was only partly recognized on adjacent frames. These are offline observations. The recording does not establish the reader's live capture rectangle, queue state or what was actually spoken.

### Reproduction

- Source MOV SHA-256 `a69dbf022a2ce9a22f8ca59da32da1659a9062ed22725103c7811659b871bd09`, 3600 × 2338, 349.61 s. Source revision `89a9063`. Local evidence is in `test-frames/dec04-220545/` (ignored by Git).
- Extract PNGs with `fps=5:start_time=0:round=up,crop=2480:400:560:1680`. The first 40 seconds start at frame 0. The second extraction uses input seek 40 s and starts at frame 200. This taller crop retains four stacked rows at 00:02.2. The earlier 2500 × 270 crop at (550, 1860) cuts off Andrea when the next caption appears.
- The stock replay aborted in preflight with Cocoa error 256. A scratch replay skipped preflight, kept the current Remote Play recognition and speaker confirmation code, and treated failed requests as empty observations. The full pass used a **two-second diagnostic deadline per request** to get past stalled frames. Every sampled frame was submitted in order without real-time pacing. Live capture can drop frames during a stall. Its recovery path and deadlines differ.
- In the first 200 frames the normal-deadline scratch replay and the 1.4.0 control both confirmed the same 16 lines. The first pass still took about five seconds on frame 22. Correct final text can hide substantial waits.

### Two reproducible misses

1. **00:40.6–00:40.8, frames 203–204.** “Ох, мами. Вот бы мне косоглазие, чтобы любоваться тобой с двух сторон.” The helper stalled at native resolution. A process sample during the next request showed Vision waiting on a semaphore in TextRecognition. On the 1240 × 200 copy, the normal deadlines produced consecutive waits of 5.07 and 60.11 seconds. These are test wall times, not measured live silence. On the same 60 frames (190–249), forcing Russian and disabling automatic language detection recovered the line at both sizes. The native-resolution Russian requests took 57 and 50 ms. This experiment changes two settings together and does not isolate a framework defect.
2. **00:45.6–00:46.0, frames 228–230.** “Я усердно молился, и ты – ответ на мои молитвы.” At native resolution only the second row survived on frames 228 and 230. Frame 229 had both rows. Confirmation never saw the complete caption twice. The Russian-only replay also missed it.

Next test a language-specific retry after a stalled request on Russian, English and mixed-language scenes. Separately test whether matching second rows around a single complete observation can recover the full caption without joining different speakers or repeating a line.

### Incorrect mirrored confirmation at 03:48.2–03:48.8

The frame shows `Монти: М-м-м...`. Frame 1141 returned that text with confidence 0.5. On frames 1142–1144 the selected reading was `...M-M-M :NTHOM` with confidence 1.0. The gate confirmed it without a speaker on frame 1144. Replaying frames 1120–1159 in isolation with the normal deadlines reproduced the same output and no slow requests. The source orientation never changed. Test orientation selection with weak interjections after a reliable speaker label. A high Vision confidence alone did not prevent a reversed reading.

### Full pass and visual checks

The diagnostic replay covered 1,749 frames and emitted 137 confirmations. Of 1,749 observations, 52 took longer than the 200 ms sampling interval, including 24 failed requests at the diagnostic deadline. Median processing time was 43 ms and p95 was 158 ms. These timings include helper restarts and local test load.

The [review table](dec04-ocr-review.tsv) pairs 82 visually checked captions with confirmations. Frame numbers identify visible examples, not necessarily the onset. Compare the spoken text after removing language cues and joining wrapped rows. Of these 82, 73 matched exactly, four differed only in punctuation, two had character substitutions, one was reversed and two were missed. The sample deliberately includes failures. It cannot estimate overall accuracy or count all extra events.

- At 04:36.8, `О-о, какой красавец!` became `0-0, какой красавец]`. At 05:13.2, `coño` became `соо`.
- At 05:36.2, 05:37.2 and 05:37.6 the gate confirmed the same visible Lucia caption three times. The middle result lost the second row and changed the ending to `а тыс`. At 05:47.4 an interface prompt was confirmed separately without a speaker. These extra events are outside the 82 reference comparisons.

Keep the original frame sequence around these failures for regression checks. The local logs are `full.jsonl`, `errors.txt`, `scaletest.jsonl`, `rutest.jsonl`, `ru-original.jsonl` and `mirror.jsonl`. The original recording, binaries and frame images are excluded from the repository.

### Build 96 follow-up

Replayed all 1,749 frames from the same MOV with the same 5 Hz crop in one extraction. The local single-pass harness logged failures, skipped preflight and used the app’s normal 5 s and 60 s deadlines. Automatic detection was disabled while keeping both English and Russian in Vision’s language list. No new model or network service is required.

| Offline check | Build 95 diagnostic | Build 96 |
| --- | ---: | ---: |
| Exact text and name, 82 selected captions | 73 | 75 |
| Punctuation differences only | 4 | 5 |
| Other character substitutions | 2 | 2 |
| Missed / reversed | 2 / 1 | 0 / 0 |
| Requests exceeding one second | 24 | 0 |
| Observations exceeding 200 ms | 52 | 55 |
| Processing time, median / p95 | 43 / 158 ms | 91 / 188 ms |

The [same 82 reference captions](dec04-ocr-build96.tsv) all had the correct speaker. The substitutions at 04:36.8 and 05:13.2 remain. The 137 confirmations in each run have different contents. Comparing the complete sequences showed three recovered lines (frames 204, 230 and 1439), the corrected Monty interjection, a punctuation change, two fewer repeated confirmations of Lucia’s line and removal of the HUD prompt. Frame 1439 was checked visually outside the selected 82.

The earlier diagnostic deadline was two seconds. The new run overlapped other tests and compilation. The measurements describe the two runs and do not isolate CPU load or predict live audio latency. The median increased. Check sustained 5 Hz capture on a less busy Mac before tuning further. The separate 48-frame bilingual fixture confirmed the opening English, Russian and English lines in order. Logs and comparison scripts are local under `test-frames/dec04-220545/updated/`.

## Recordings and methods

Tests ran on a Mac17,9 with macOS 27.2.1, build 26B131, using an optimized Swift build and Vision with Russian and English enabled. Both versions received the same capture regions and annotations at 5 Hz. The baseline was built from the `v1.3.0` tag. The new version was tested with Remote Play on and off. The source frames came from user recordings of gameplay. The recordings do not identify the network codec settings or the connection conditions between the Mac and the console.

| Scene | Source region, pixels | Frames | Lines and objectives | Scene details |
| --- | ---: | ---: | ---: | --- |
| Drive to Peewees (`development`) | 2200 × 400 | 50 | 6 | Dark scene in motion, three short replies and an objective fading in |
| Before the concert (`heldout`) | 3200 × 340 | 56 | 7 | Colored speaker names, speaker changes and intervals without subtitles |
| Party (`party`) | 2500 × 510 | 55 | 7 | Two subtitles visible at once, the line “Во!” and a partially cropped top line |
| Investment (`investment`) | 2500 × 510 | 60 | 5 | Another recording with a speaker change and an objective. Held out after the candidate selection fix for the party scene |
| Negative control (`negative`) | Two source regions | 57 | 0 | A moving car with a minimap and an interior with a UI element |

Frame annotations record visibility intervals, speaker names, event types and line breaks. Intervals include the first frame and exclude the end frame. Each frame represents 200 ms. For lines already visible at the start of a clip, timing starts at the first available frame. A short line is a dialogue line of up to 15 characters after normalization. Original quality means the quality of the recording. For the compressed variant, each region was downscaled to 52% on both axes and saved as 4:2:0 JPEG with FFmpeg's `-q:v 14`. For the quality-switch variant, the middle third of each scene was downscaled, enlarged back to its original size and saved with `-q:v 18`. Frame geometry stayed constant across that transition.

The pre-confirmation character error rate (CER) covers all visible text, including names and punctuation, on each frame. Confirmed-line CER uses the Levenshtein distance on the text sent for speech. The scorer normalizes case and runs of whitespace. It counts extra events, duplicates and speaker mismatches separately. It matches the nearest visible reference up to a normalized distance of 0.65. A partial line can match a reference and still have a high CER.

For latency measurements, the harness warms up Vision on a sequence of frames, clears history and replays the clip in real time. If it falls behind by a full interval, it skips stale frames. OCR latency starts at the first visible frame and includes decoding, Vision, text selection and confirmation. P95 is an order statistic over confirmed events and can equal the maximum in a short scene. CPU usage covers the harness process during the measured interval, with 100% equal to one core. RSS is the process's peak resident memory over the entire run, including warm-up.

## Recognition results

Each row covers 221 frames, 25 visible events and 880 characters of reference speech text. Five lines were short. All six combinations of quality and mode confirmed all 25 events. The recognized name matched the reference for every matched event. A partially recognized line can count as a confirmed event, with the missing characters counted in CER.

| Quality | Mode | Frame CER | Spoken-text CER | Extra events | Confirmation P50 / P95, ms | Vision P50 / P95, ms | Retries with processing |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Original | 1.3.0 | 1108 / 13964 | 26 / 880 | 0 | 304 / 510 | 77 / 120 | 0 |
| Original | Remote Play | 1104 / 13964 | 26 / 880 | 0 | 299 / 511 | 76 / 107 | 4 |
| Compressed | 1.3.0 | 1223 / 13964 | 43 / 880 | 2 | 276 / 471 | 64 / 117 | 0 |
| Compressed | Remote Play | 1178 / 13964 | 43 / 880 | 1 | 268 / 462 | 60 / 120 | 33 |
| Quality switch | 1.3.0 | 1184 / 13964 | 26 / 880 | 0 | 297 / 524 | 77 / 110 | 0 |
| Quality switch | Remote Play | 1138 / 13964 | 26 / 880 | 0 | 284 / 484 | 71 / 119 | 8 |

The main series measured successive versions of the candidate. After that series, the short-word check moved to confirmation across independent frames, and the speaker-name preservation check was extended to single lines. The compressed drive, both heavily compressed scenes, targeted dialogue lines, screenshots and the one-minute stress test were rerun on the final code.

At original quality, P95 increased by 0.6 ms against a budget of +50 ms, within the variation between individual runs. Both series processed all 663 submitted frames. On a separate control of 57 frames containing UI elements, both versions produced zero events. None of those 57 frames triggered tone-curve processing.

On the compressed drive, the release version first queued the fragment “Отправл” and then the full objective. Remote Play mode queued only the full objective. At the compressed party, both versions spoke the extra line “А. А. леи. леи.” when the Partygoer's subtitle moved outside the region. This was a second, incorrect transcription of the dialogue. No other duplicates occurred in the annotated scenes. Both versions lost parts of wrapped lines, including the second line of the Partygoer's first remark. At original quality, all five short events were preserved.

On the three compressed scenes outside the tuning clip, the new build produced identical confirmed text with Remote Play off and on, including the remaining errors. Before the concert, both settings produced 9 character edits before confirmation. The party scene produced 912 and 910, respectively, and the investment scene produced 150 with each setting. The investment scene was held out until the speaker-name check was refined. Both modes read all 5 events there, with one character error in the confirmed text. These independent recordings have yet to show a reproducible improvement in spoken text. The mode is opt-in.

A separate test increased the loss of detail by downscaling to 32% of the original size and encoding as 4:2:0 JPEG with `-q:v 25`. On the 60 investment frames, both versions preserved all 5 events and their speaker names. Frame-level errors fell from 285 to 282. Both versions made 3 errors in 201 confirmed characters. On the 56 frames before the concert, both versions preserved 7 events and misread one name. Enabling Remote Play reduced extra events from 2 to 1 and increased confirmed-text errors from 37 to 38 in 257 characters. Confirmation P95 rose from 678 to 721 ms under this heavy loss of detail.

| Quality | Mean process CPU across four scenes, 1.3.0 / Remote Play | Peak RSS across four scenes, MiB, 1.3.0 / Remote Play |
| --- | ---: | ---: |
| Original | 31.1% / 31.7% | 258 / 258 |
| Compressed | 21.8% / 21.2% | 173 / 135 |
| Quality switch | 28.8% / 28.5% | 271 / 218 |

Early diagnostic runs showed individual Vision requests taking up to 14.5 s while the Apple Neural Engine (ANE) initialized. One run processed 2 of 56 frames. The harness was reusing the same timestamp during warm-up, causing the stale-frame check to skip some inputs. The timestamps were corrected. The main table measures the warmed-up loop. Compiling models from a cold start remains a separate source of delay on this Mac.

## Filter comparison

Each variant processed the same 50 compressed frames of the drive. For this comparison, each filter ran on every frame. The full-color original provided color and geometry. The reference contained 2079 character observations across the frames and 120 characters across six events to confirm.

| Variant | Frame-level edits | Spoken-text edits | Extra events |
| --- | ---: | ---: | ---: |
| Original compressed frame | 152 | 0 | 1 |
| FFmpeg decode and PNG output only | 161 | 0 | 0 |
| Soft luma and chroma mask | 125 | 9 | 1 |
| Gentle RGB curve | 94 | 1 | 0 |
| CLAHE, 48-pixel tiles with interpolation | 129 | 0 | 0 |
| Mild luma sharpening | 172 | 0 | 0 |
| Chroma denoising | 163 | 1 | 0 |
| 1.5× Lanczos upscaling | 154 | 0 | 0 |
| Inversion | 179 | 9 | 1 |
| Three-frame median | 118 | 0 | 0 |
| Three-frame weighting (1, 2, 5) | 117 | 0 | 0 |
| Weighting and RGB curve | 111 | 1 | 0 |

The extra event disappeared after FFmpeg decoding alone. Its absence from the preprocessed images cannot establish which filter helped. The app's conditional retry was tested separately on the original decoded buffer.

Averaging used only frames already captured. The history was cleared when the intersection over union of the edge maps fell below 0.6. Weighting changed at least one pixel in 29 of the 50 frames. Adding averaging to the gentle curve produced more character errors than the curve alone on this clip. In the shipping experimental setting, history helps compare text and the second Vision request uses only the current frame. The filter trials used precomputed images to measure recognition. The live-mode measurements above include the cost of processing and selecting a result.

## Quality detection and load

In the dark Peewees scene, the quality check flagged 2/50 original frames and 49/50 compressed frames. In the quality-switch test at constant frame size, it flagged 0/16, 16/17 and 1/17 frames in the three successive segments. Before the concert, it flagged 9/56 original and 53/56 compressed frames. The investment drive yielded 2/60 and 57/60. The original party frames were already JPEGs. The check flagged 54/55 original and 54/55 recompressed frames, illustrating its sensitivity to game textures and how a recording was saved. On the original party footage, only 2 of 55 frames triggered additional processing.

A separate stress test replayed 300 party frames at 5 Hz for 60 seconds. A game speech queue running in parallel took previously saved events from the same recording and delivered the first audio buffer for 24 events using the male and female VoiceDesign 1.7B voices. Playback used zero volume and 1.25× speed. The audio report covers latency from visible text to audio and a live capture of a test window. [Audio measurements](remote-play-audio.md)

| Interval, s | Quality | Fresh frames | Vision P50 / P95, ms | OCR process CPU | Mean GPU usage, whole Mac | Processing attempts |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 0–20 | Original | 100 / 100 | 70 / 145 | 29.1% | 63.9% | 6 |
| 20–40 | Compressed | 100 / 100 | 48 / 98 | 16.9% | 61.0% | 1 |
| 40–60 | Alternating quality | 100 / 100 | 69 / 102 | 24.8% | 61.3% | 2 |

The run skipped 0/300 fresh frames. Across the full interval, the OCR process used 23.6% CPU. Peak RSS, including warm-up, was 303 MiB. The AGX driver reported 112 samples of system-wide GPU usage averaging 62.1%. This includes synthesis, other open applications and system rendering. This test used recorded frames.

## Comparison with version 1.4.0, December 2

Eight GTA recordings from November 29 and December 1 were available on the desktop. Seven had already been replayed in full. The three December recordings were 59.02, 81.74 and 142.57 s long, with their last tested frames at 58.8, 81.6 and 142.4 s, respectively. The last timestamps in the four November runs were 137.4, 22.8, 25.2 and 81.2 s. Segments from those recordings can be used to retest known errors.

The independent test used the entire remaining recording, a nighttime chase from November 29 at 21:01:13 (`chase`). All seven unlabeled lines are legible in the source frames. Two short replies are visible for just 1.0 and 0.6 s. The file contains no network telemetry, and the scene does not establish two distinct levels of natural degradation. After the experimental code was frozen and before any of the three modes ran on the scene, the text and intervals were manually annotated on a 5 Hz grid. The 2480 × 380 region starts at (560, 1850) in a 3600 × 2338 source. All 210 frames were saved as PNG without scaling. The reference contains 145 characters and 162 frames without subtitles.

Both controls were built from tag `v1.4.0` (`7e565a67dee92f2f6dacd0842fcb07cad29a8221`). The candidate, based on the same tag, could combine the current frame with one or two previous frames. Its executable had SHA-256 `db30071173ac52f8b0ee0cafd627ab3ee4e12047f7cea60f6571f661aa6dcb09`. All three modes used the same frames at 5 Hz, Russian and English in Vision, the same warm-up and a history reset. The table gives character edits in confirmed text divided by the reference length. Event counts include objectives.

| Recording and interval, s | Frames | Events / short lines | 1.4.0 off | 1.4.0 on | Candidate on |
| --- | ---: | ---: | ---: | ---: | ---: |
| **Independent**, Nov 29 21:01:13, 0–41.97, original quality | 210 | 7 / 2 | 1/145 | 1/145 | 1/145 |
| Archive, Dec 1 21:06:25, 0–11.2, original quality | 56 | 7 / 1 | 0/257 | 0/257 | 0/257 |
| Archive, Dec 1 21:22:56, 0–11.0, JPEG at 52% scale | 55 | 7 / 1 | 42/302 | 42/302 | 42/302 |
| Archive, Dec 1 21:14:27, 25.0–37.0, JPEG at 32% scale | 60 | 5 / 0 | 3/201 | 3/201 | 3/201 |
| Archive, empty intervals on Dec 1 at 21:14:27 (53.8–59.0) and 21:22:56 (84.8–91.0) | 57 | 0 / 0 | — | — | — |

On the independent recording, all modes confirmed 7/7 lines on the same frames, including 2/2 short replies. Each missed only the period at the end of one short reply. There were no extra events or duplicates. The scene has no speaker labels. On the three archived dialogue scenes, each mode read 19/19 events and preserved both short replies and all labeled speaker names. Aggregate CER on those scenes was 45/760 for every mode. At the party, each mode produced one extra event that the scorer could not match to a visible line. The 57 empty archive frames produced zero events.

Confirmation latency on the chase was measured twice, reversing the order of the three modes for the second run. For each mode, timestamps from the first series were then replayed once in an empty game speech queue with warmed-up Russian VoiceDesign 1.7B voices, 1.25× speed and zero volume. All intervals start when the subtitle appears. “First buffer” is the handoff to the player. Physical audio output was outside the measurement.

| Mode | Confirmation P50 / P95, ms, series 1 | Confirmation P50 / P95, ms, series 2 | First PCM P50 / P95, ms | First buffer P50 / P95, ms |
| --- | ---: | ---: | ---: | ---: |
| 1.4.0 off | 254 / 261 | 262 / 278 | 372 / 383 | 379 / 389 |
| 1.4.0 on | 252 / 315 | 242 / 275 | 375 / 423 | 384 / 427 |
| Candidate on | 254 / 297 | 251 / 299 | 365 / 404 | 373 / 410 |

All seven lines reached the player in each mode. With seven observations, P95 equals the maximum. The candidate's confirmation P95 was 36 and 21 ms higher than standard OCR in the two runs. All six runs confirmed each line on the same frame.

**Release decision.** The relative improvement on the independent scene was exactly 0%, calculated as `1 − (1/145) / (1/145)`. The release threshold was 15%. Bulk character settings therefore ship with OCR 1.4.0. Evaluating processing under moderate and severe natural degradation still requires fresh gameplay footage showing both levels.

## Halifax chase, December 2

The new Remote Play recording from 13:35:20 runs for 4:12.53. Manual annotation of the source video identified 81 Russian dialogue lines with nine distinct speaker labels. The annotations were frozen before reviewing the output from any of the three harnesses. All received the same 1263 frames at 5 Hz without scaling or recompression. Two lines were visible at once in 62 frames, and three in two frames. A further 625 frames were empty. A 2480 × 400 region starting at (560, 1680) in the 3600 × 2338 source captured all three lines.

| Mode | Confirmed | Short lines | Edits / characters | Confirmation P50 / P95, ms | Additional Remote Play passes |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1.4.0, standard OCR | 80/81 | 31/31 | 35/1917 | 264 / 288 | 0 |
| 1.4.0, Remote Play | 80/81 | 31/31 | 35/1917 | 265 / 289 | 3 |
| Experiment `23415e8`, Remote Play | 80/81 | 31/31 | 35/1917 | 268 / 286 | 3 |

All three modes produced the same text, speaker name and confirmation frame for each event. The names were correct on all 80 confirmed lines. After normalizing case and whitespace, 72 lines matched character for character. There were zero extra events or duplicates in the entire clip. The agreed release threshold was a 15% relative reduction in CER. The reduction on this clip was 0%. Across this clip and the November chase, each mode had 36 edits in 2062 characters. Build 33 uses OCR 1.4.0.

The built-in quality check flagged 240 frames for signs of degradation, including 121 with visible dialogue. Both Remote Play modes made three extra passes. The candidate never selected frame fusion. The level of network compression was not independently established. Testing fusion itself still requires dialogue with enough natural blur or blocking to trigger the filter.

The 1:10–1:23.2 segment was replayed separately with the modes in reverse order. All three again confirmed 13/13 lines, with one character edit in 247 characters. Halifax's “Ох... ух!” determined P95 for this segment, at 835–845 ms in the main run and 841–859 ms in the repeat. The table gives times for the whole recording, ending at text confirmation.

- At **0:46**, the reader correctly removed the language tag “[По-испански]” (“in Spanish”) before speech. In the line itself, “что ли?” became “чо ли?”.
- At **1:16**, the reader separated the simultaneously visible lines from Lucia and two passersby who shared a speaker label. Each line was confirmed once.
- At **2:23**, a tourist's line was the only complete miss. It is visible from 143.508 to 143.875 s in the source MOV. In the main run, Vision recognized both name and text in one frame. The subtitle disappeared before the second observation required for confirmation. The reader confirmed Lucia's next line. A separate diagnostic used 3.2 s of the source starting at 142.1 s. Shifting the sampling grid by 100 ms at the same 5 Hz yielded two consecutive observations of the tourist. The shipping Remote Play mode then confirmed both speakers. This repeat was excluded from the final CER.
- At **3:57**, a faint “Угу.” (“Uh-huh.”) appears below Jason's line without a speaker label of its own. OCR missed it. The annotations group lines without a new label with the preceding line. The image alone cannot establish who speaks that line.

To reproduce the run, use `--paced`, tag `v1.4.0` and commit `23415e8` with identical warm-up and history resets. The FFmpeg filter was `fps=5:start_time=0,crop=2480:400:560:1680`. The TSV contains the scene under `fresh-20261202-133520`. The SHA-256 of the header and just this scene's rows is `1c34ec534bad9e668c9b3c54fbab364f706253f6aae05dc5e65076f93d420271`. A separate audio run covers 00:24–00:44 of the same recording. [Annotations](../Tests/RemotePlay/annotations.tsv) · [Time to first audio buffer](remote-play-audio.md#phone-call-and-passersby-december-2-2026)

## Short lines, language tags and speaker changes

Four capture regions and their four compressed variants were tested on an actual screenshot of “Брат Гуардиа” (“Guardia Brother”). Both sequences queued the quoted speaker label “Брат Гуардиа” and the text “Эй, похоже, в наши ряды затесалась крыса”. The reader removed the language tag when preparing the line for speech. In the smallest compressed region, raw OCR returned “Эй. лохоже.”. The event had already been confirmed from a larger region. This static test covers OCR and speaker-label parsing.

A separate synthetic sequence of 33 frames changed colored speaker labels in the same position. The reader accepted “Джейсон — Э-э-э... Чего?”, then “Братья Гуардиа — Давай.”, followed by one “Беги!” (“Run!”) each from Jason and Lucia. It suppressed Lucia's repeat after the line disappeared for two frames. After seven empty frames it accepted her next “Беги!” as a separate command. The reproduction commands are below.

## Frame fusion experiment after 1.4.0

The experimental version is preserved on the local branch `codex/remote-play-ocr2-experiment`. Commit `23415e8` freezes the candidate source before the final measurements. Instructions and per-filter results are in `Tests/RemotePlay/fusion` on that branch.

The 50-frame drive to Peewees contained six events and 120 reference characters. With artificial downscaling to 32% and JPEG q25, standard 1.4.0 produced 11 errors in confirmed text, Remote Play 1.4.0 produced 10 and the candidate produced 7. All three confirmed six events and produced two duplicates. With clean input the error counts were 1/1/1, and at 52% resolution they were 0/0/0. These measurements used the development scene.

Combining two or three previously observed stable frames helped under heavy compression. Applying fusion to every frame at moderate compression lost a short line. The candidate therefore checks whether the history is suitable before retrying. Across 44 synthetic frames, seven events were confirmed on the same frames as in 1.4.0, including identical commands from different characters.

## Reproducing the tests

### Baseline from the 1.4.0 tag

The script builds a baseline from the tag and a second version from the current source. In the shipping build, both use OCR 1.4.0. To test the frozen experiment, follow `Tests/RemotePlay/fusion/README.md` on branch `codex/remote-play-ocr2-experiment` and pass the resulting `bin` directory to `measure.py`.

```sh
work=$(mktemp -d)
bash Tests/RemotePlay/build-replay.sh "$work/bin" v1.4.0
python3 Tests/RemotePlay/measure.py "$work/bin" "$clips" "$work/results" party investment \
    --modes v140-off,v140-remote,remote
python3 Tests/RemotePlay/score.py party "$work/results"/party.*.jsonl --annotations "$annotations"
```

For a release decision, set aside independent scenes before tuning the candidate. Calculate aggregate CER by dividing the total edits by the total reference characters across those scenes. The minimum relative improvement is 15% of the standard 1.4.0 CER. Also compare missed short lines, speaker names, false events, duplicates and time to audio. If the baseline CER is zero, relative improvement is undefined.

### Historical comparison with version 1.3.0

The harness takes directories of consecutive, already cropped frames. To test your own recordings, substitute local directories and an annotation TSV with columns `scene`, `first`, `end`, `name`, `kind` and `text`. Specify the start and end of visibility as zero-based frame numbers. Use `dialogue` or `objective` for `kind`. The repository includes a synthetic frame generator for testing without game recordings.

```sh
work=$(mktemp -d)
python3 Tests/RemotePlay/prepare.py "$work/clips" \
    "$clips/driving" "$clips/backstage" "$clips/party" "$clips/driving-hud" "$clips/investment"
bash Tests/RemotePlay/build-replay.sh "$work/bin"
python3 Tests/RemotePlay/measure.py "$work/bin" "$work/clips" "$work/results" \
    development heldout party investment development-compressed heldout-compressed \
    party-compressed investment-compressed development-switch heldout-switch party-switch investment-switch negative
python3 Tests/RemotePlay/score.py party "$work/results"/party-compressed.*.jsonl --annotations "$annotations"
```

Image preparation requires FFmpeg and ffprobe. The filter experiment script also requires NumPy. To compare filters, the baseline harness receives the original colors and the transformed image separately.

```sh
python3 Tests/RemotePlay/variants.py "$work/clips/development-compressed/frames" "$work/variants"
"$work/bin/baseline" "$work/clips/development-compressed" baseline "$work/variants/weighted" > "$work/weighted.jsonl"
python3 Tests/RemotePlay/score.py development "$work/weighted.jsonl" --annotations "$annotations"
```

The short-line check uses the same executable and Apple Vision.

```sh
swift Tests/RemotePlay/Cues.swift "$work/cues"
# For the English → Russian → English opening sequence, use a separate folder.
swift Tests/RemotePlay/Cues.swift "$work/bilingual" --bilingual
"$work/bin/candidate" "$work/bilingual" remote
"$work/bin/candidate" "$work/cues" remote
```

Run the quality check without Vision and measure system load separately with these commands.

```sh
"$work/bin/candidate" "$work/clips/party" --quality
python3 Tests/RemotePlay/measure.py "$work/bin" "$work/clips" "$work/load" stress --modes remote --gpu
```

To add a concurrent speech workload, run the audio harness in a separate process with events from the same recording. Keep the main latency comparisons separate from AGX polling.
