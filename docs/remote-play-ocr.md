# PS Remote Play OCR evaluation

On a fresh installation, the GTA VI profile starts in Game mode with **PS Remote Play OCR** enabled. Change it in **Characters… → Settings** for each game. Include the speaker names and all subtitle rows in the selected region. Larger in-game text helps when compression blurs the letters.

The first two sections describe the current source. [Changes since 1.7.5 (126)](../CHANGELOG.md#unreleased). The dated observations below them record the behavior of earlier builds. [Four-excerpt playback test](research/performance-build123.md#playback-on-the-four-excerpts) · [Test instructions](#reproducing-the-tests)

## How recognition works

The first Apple Vision request uses the original pixels from the selected region. The reader uses the explicit English and Russian recognition languages with automatic language detection disabled. Vision still performs accurate recognition and language correction locally. A parsed speaker label keeps the current reading direction even when a short utterance scores poorly. The reader measures the sharpness of visible strokes and changes in brightness at block boundaries. It compares two consecutive observations and enables processing when the degradation persists. It keeps up to three sparse edge maps, timestamps and OCR results. The selected region is copied as each frame arrives, so ScreenCaptureKit gets its buffer back at once. A change in capture geometry, a stopped stream or a new session clears the history. Under load, a newer frame can replace a pending one.

Capture delivers up to 30 frames a second, and [CaptionSampler.swift](../Sources/CaptionSampler.swift) chooses the ones Vision reads. It reduces each crop to a map of thin bright strokes, which takes about 0.1 ms. When a row of text gains at least 80 pixels of new strokes, that frame is read at once and another one about 60 ms later (100 ms in standard capture) to confirm the words. Otherwise reading continues at 8 Hz (125 ms) with Remote Play and at 5 Hz (200 ms) in standard capture. Camera cuts and flashing lights can look like new text, so extra reads are limited to four a second. If the picture stops changing, its last frame is still read, and read again when its caption is new. The region preview stays at 5 Hz. [Effect on latency and load](research/subtitle-to-sound-dec25.md)

A second request can check a mirrored orientation, the script of a short line or an image with a gentle tone curve. For an ordinary Remote Play retry, the reader estimates cost from the first pass including communication with the helper. It skips that retry if the estimate exceeds the time left or a newer frame is waiting. A complete line can qualify for the extra time described below. Once the reading direction is established, an empty result with no text edges needs no mirror check. A single request can still exceed the interval.

For Game mode with Remote Play OCR, three reliable matching readings can establish a stable speaker caption. The last reading must come from one pass on the original crop, include a parsed name and have no highlighted objective. The reader checks bright strokes over the entire area, including space above and below the line. A newly visible or missing high-contrast mark triggers fresh OCR. The reader can reuse the result for up to two samples within 260 ms of the last full check. It keeps at most 1 MiB of stroke data without retaining the source buffer. Preview and large crops bypass reuse. [Build 112 test conditions and limits](research/performance-build112.md)

The reader compares line positions, Vision confidence, speaker labels, objective text and agreement with the previous fresh line. It uses Vision's normalized coordinates to measure the objective color and the proportion of bright pixels in the original region. Most lines need two independently captured frames. A sequence in which every confidence score is below 0.5 needs three. The existing additional checks apply when the language changes. Short words without a speaker label or punctuation must match letter for letter. This prevents two different fragments of a fading-in objective from being confirmed as a separate line.

### Brief subtitles and delayed frames

In Game mode with Remote Play enabled, the reader can confirm a single complete line of dialogue from one frame. The new text must be centered, clear of the crop edges, end in sentence punctuation and score at least 0.95. A second pass with adjusted contrast must agree apart from case and score at least 0.9. A named reply needs at least three normalized characters. Unsigned dialogue must also have an established reading direction and language, an uppercase beginning, one row, at least 18 original characters, 14 normalized characters and three words. The shortcut excludes objectives, multiple replies and language changes. A missed time budget or disagreement leaves the usual frame checks in place. Remote Play also accepts a two-row speaker caption when a single high-confidence full reading is immediately preceded and followed by its identical normalized lower row alone. Each observation must have confidence of at least 0.8 and the lower row must contain at least 16 letters or digits.

With Remote Play the reader gives a complete, high-confidence caption up to 775 ms for both reads when a newer frame is waiting. This includes time already spent in the queue. The reader reserves 1.25 times the previous contrast pass duration, bounded to 62.5–325 ms. Other results keep the 650 ms limit relative to the newest frame. Even with extra time, each crop gets at most two passes.

The reader allows two extended checks in a rolling 650 ms window. A single unsigned row checked within 156.25 ms of observation can bypass this quota when the waiting frame is also within that interval. Mirror and language retries still use the ordinary budget. Earlier tests show how the [fixed allowance on 121](research/performance-build121.md) and [estimate based on the primary read on 122](research/performance-build122.md) led to the [separate contrast estimate on 123](research/performance-build123.md#where-the-short-line-was-lost).

If a new frame chosen for reading replaces a pending frame, the reader can copy the displaced subtitle and matching NPC region into private memory. It keeps at most two pairs with evidence of text strokes, each at most 524,288 pixels combined. When full, it retains the stronger of the two earlier samples and the newest candidate. It processes them in time order, skipping copies older than 650 ms. No new copies enter while this batch drains. The next read takes the latest frame. This bounds the backlog. Preview, ordinary capture and oversized regions keep the latest-frame strategy.

### Overlapping rows and repeated dialogue

A new lower row can pass the same-frame check if the upper row was already accepted and remains visible. Both rows must be unsigned dialogue in the established language. The new row needs at least 14 normalized characters and three words. The reader keeps the same occurrence and sends only the added text to speech. Two entirely new rows still need the ordinary checks. [Timing limits and playback comparison](research/performance-build121.md)

Before choosing the dialogue column, Game mode filters controller labels such as `R1` and accompanying uppercase menu text. Highlighted objectives are exempt. A readable button on an otherwise empty frame saves a mirror check. With Remote Play enabled, an unsigned `Bce!` in Russian dialogue keeps its original spelling in the raw caption and uses «Все!» for comparison and playback. A spoken row survives seven fresh misses. Eight misses over at least 0.9 s allow a new occurrence, so frequent reads of a changing picture do not repeat a visible line. A reading that only adds letters at the end of the previous one counts as text still being typed and starts the confirmation again. A short last word such as «ask.» stays with the row above it even though its box is much lower. A confirmed change of speaker or dialogue can still play immediately. A genuine identical reply from the same speaker within that gap can be suppressed. [Build 114 results and controls](research/performance-build114.md)

In the GTA VI preset with Remote Play enabled, Vision can misread «Кэл» as «Кол» and «Мэнди» as «Манди», even on two passes of the same frame. A single continuously visible line with the same normalized words keeps its occurrence through this spelling change. A correction to «Кэл» or «Мэнди» can update a pending reply. A gap, different text or two separate rows with the same words still allow a new speaker. [Regression test](../Tests/SubtitleGateTests.swift)

## Recovery after a stalled request

The reader prepares Vision off the main actor while loading its catalogue and voice settings. The bilingual preparation image is at most 960 × 128 pixels. The live crop keeps its original size. The preview awaits any existing preparation task. When an idle preview closes for a redraw or for live capture in Game mode or Remote Play, the next capture can take its initialized helper. Only the process and pipes move. The previous owner closes permanently and the next capture starts with fresh orientation, frame history and dialogue state. An unfinished exchange, failed process or canceled selection cannot transfer the helper into live capture. [Startup trials](research/performance-build117.md#ocr-startup)

With Remote Play enabled, the reader starts a fresh helper on the first live crop if no preparation task or preview worker is available. The stream can begin delivering frames immediately. Existing preparation and preview transfer still take precedence. Vision may still need to compile its model on the first request after an OS change. [Fresh worker measurements](research/performance-build118.md)

[OCRWorker.swift](../Sources/OCRWorker.swift) sends the selected BGRA crop through private pipes to [ReaderOCR](../OCR/ReaderOCR.swift). The helper returns text, bounds and confidence scores. The app owns capture, confirmation, history and the speech queue. A deadline covers writing the crop and receiving the result. There is no timer while the worker is idle.

| Worker state | Deadline in 1.7.5 |
| --- | --- |
| Warm | 1.5 seconds, including any retry. |
| First request | Check once a second for an explicitly suspended process. From four seconds onward, also stop a blocked first write or a helper with less than 100 ms of accumulated CPU time. |
| Possible model compilation | Allow up to 60 seconds when the helper has done substantial work or CPU usage is unavailable. A stalled compiler can still use the full allowance. |

The helper logs the time to the first crop and first Vision request without logging pixels or text. [Stall trials and cold-start limits](research/performance-build123.md#recovery-from-an-unresponsive-helper)

If Vision returns an explicit request error, the helper clears the failed request. Preparation and the first live pass can retry once within the original deadline. A live retry uses the second pass for that frame and requires that no newer sample is waiting. Unsupported languages, transport failures and timeouts bypass this retry.

After an unrecovered live error the reader discards incomplete observations and saved crops, then retries the latest available frame after one sample interval. Further failures wait 0.5, 1, 2, 4 and then 8 seconds. Successful recognition clears the delay. If preparation times out, live capture starts with a fresh helper. Pressing Stop closes the active helper and cancels unfinished preparation. Missing helper binaries and unsupported recognition languages are reported as setup errors. Loss of screen recording permission and a stopped screen capture stream still require separate attention.

**Why use a helper?** On build 78, both the live Vision detector and preparation waited inside the same process without deadlines. Build 80 isolated recognition and allowed five seconds per warm request. Build 114 added the four-second startup check. Build 123 shortened the warm deadline and added suspension checks. Replay wall time includes communication and Vision execution. The historical parent CPU field excludes work in the helper.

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

## December 5 live observations in build 99

Subtitle Reader 1.7.1 (99) was capturing GTA VI from PS Remote Play in Game mode with the installed Russian dubbing profile. The game and capture continued throughout these checks. Times are local to Tbilisi (UTC+4).

### Duplicate playback after a speaker label changes

- At 22:41:31, the live history stored `Ну, пахнет лучше, чем у Буби.` twice about 250 ms apart. The text has one catalogue phrase and one imported take, `0074BE60.wav`. The two history records have distinct occurrence IDs, with raw speaker labels `Лусил` and `Лусия`. A separate manual playback from the same profile started and finished in the interface using take `1499B059.wav`.
- A diagnostic ran the build 99 `SubtitleGate`, `Reader`, history store and saved-audio player in a temporary profile. It sent four frames 250 ms apart, with labels `Лусил`, `Лусил`, `Лусия`, `Лусия` and the same text. The gate emitted two IDs, the store wrote two history rows, and both IDs completed automatic playback of the same silent fixture. The four-frame control with a stable `Лусия` label produced one event, one history row and one completed playback. The live history records recognition events, so the number of completed playbacks at 22:41:31 remains unknown.
- Build 99 used the recognized speaker key to identify the active subtitle. Correcting a name could give a continuously visible subtitle a second occurrence ID. [Build 100](#build-100-speaker-correction) tested the correction alongside genuine changes of speaker and dialogue.

### Catalogue correction missed two lines

- At 22:51:35, the history kept `Автоматическая система. Нажмите клять». Что?`. The imported reference row `story/1087/c395f916` reads `Автоматическая система. Нажмите «пять». Что?`. The reference includes `Что?` in the same line. At 22:51:43, the next prompt was correctly restored to `Чтобы продолжить на испанском, нажмите «два».` after OCR inserted a period.
- At 22:41:42, the history kept `Нормально мы выглядим? Ну. для У.`. The imported reference row `story/0879/64290759` reads `Нормально мы выглядим? Ну, для Y.` and has imported take `0E224AAC.wav`. Both malformed strings have synthesis entries in the audio cache. Use both lines to check catalogue matching and preferred recording selection, including punctuation and mixed-script letters.

### Live CPU and memory

The first sample ran from 22:51:27 to 22:52:31 during an in-game phone call. The second ran from 22:54:40 to 22:55:13 and recorded 14 subtitles, mostly from Lucia and Mia. macOS `top` sampled the three processes every two seconds. The table uses the 30 and 15 intervals after the respective initial snapshots. CPU is relative to one logical core on this 15-logical-core Mac. Memory is the per-process `MEM` footprint reported by `top`.

| Process | Phone call mean / peak CPU | Phone call memory | Lucia and Mia mean / peak CPU | Lucia and Mia memory |
| --- | ---: | ---: | ---: | ---: |
| Subtitle Reader | 23.1% / 61.3% | 94–103 MiB | 38.6% / 83.1% | 95–109 MiB |
| ReaderOCR | 39.9% / 54.8% | 12–38 MiB | 40.8% / 55.8% | 12–37 MiB |
| Subtitle Reader and ReaderOCR | 62.9% / 103.0% | | 79.4% / 120.1% | |
| PS Remote Play | 8.7% / 9.9% | 50 MiB | 9.3% / 10.4% | 50 MiB |

The combined peak is the highest sum from a single interval. Process memory can include shared allocations. During the second sample, 16 readings from the AGX driver measured a mean GPU utilization of 63.6% and a range of 57–78% for the whole Mac, including PS Remote Play, rendering and other open apps. Both samples were taken with capture active, with no capture-off baseline for measuring the reader's share of GPU utilization.

## Build 100 speaker correction

The GTA VI gate treats `Лусил` and `Лусия` as readings of one speaker when the same normalized text remains visible and only one row has that text. It sends a confirmed correction in a separate event. The reader updates the speaker and raw caption in the original SQLite row. This update preserves the time, order, catalogue phrase and any manual speaker assignment. It skips catalogue matching and the speech queue. A later reading of `Лусил` on that subtitle keeps the confirmed name.

The playback test failed on build 99 with duplicate history entries. Build 100 produced one successful automatic playback and one history row with `Лусия` under the original ID. A different speaker saying the same line and a new appearance after a gap each played separately. The gate test also covers two visible rows with identical text and different labels.

The OCR gate now bounds its edit-distance calculation using the same algorithm as catalogue correction. A local optimized Swift benchmark timed 30,000 comparisons over three subtitle pairs in five runs at a limit of eight edits. Median time fell from 1,154.1 ms to 226.5 ms, with identical distance totals. This measures the string comparison step.

### Live capture and load after the fix

The packaged 1.7.1 (100) app reopened the GTA VI profile and used the window selection saved by build 99. After the user authorized Screen Recording, capture started in the same Remote Play session. At 23:06:50, it stored `Лусия: Эй, Джей, сюда.` once. The main window showed VoxCPM2 loading and then enabled playback of the last completed line. At 23:09:19 and 23:09:20, Santino and Lucia each said `Доброе утро.` and each got a history entry. The controlled playback test exercised the specific refinement from `Лусил` to `Лусия`.

The first sample ran from 23:05:32 to 23:06:15 with the game paused at its menu. The second ran from 23:06:43 to 23:07:47 during gameplay with one new subtitle. The third ran from 23:08:50 to 23:09:54 during a conversation with 13 new history entries. `top` produced 20, 30 and 30 intervals after its initial snapshots. CPU is relative to one logical core and memory is each process's `MEM` footprint. The build 99 samples used different scenes.

| Process | Paused mean / peak CPU | Paused memory | First gameplay mean / peak CPU | First gameplay memory | Conversation mean / peak CPU | Conversation memory |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Subtitle Reader | 2.2% / 2.5% | 58 MiB | 6.2% / 25.9% | 58–91 MiB | 14.9% / 65.5% | 77–79 MiB |
| ReaderOCR | 43.0% / 46.8% | 251–479 MiB | 28.9% / 40.8% | 294–476 MiB | 38.0% / 51.4% | 254–524 MiB |
| Subtitle Reader and ReaderOCR | 45.2% / 49.1% | | 35.1% / 60.9% | | 53.0% / 96.1% | |
| PS Remote Play | 8.6% / 9.4% | 50 MiB | 7.8% / 8.6% | 50 MiB | 8.0% / 8.8% | 50 MiB |

Device-wide GPU utilization averaged 61.0% with a 64% peak in the pause menu, 63.7% with an 86% peak during the first gameplay sample and 63.8% with an 81% peak during the conversation. This includes Remote Play, other programs and system rendering. Short samples taken after synthesis found the idle VoxCPM2 worker at 2,885–2,890 MiB. The packaged OCR helper is byte-identical to build 99. Its footprint varied across the live samples.

At 23:09:50, the history saved `Лусия: Возьми мне «Текилу санрайз».` followed by a separate unlabelled event with the raw text `усия: Возьми мне «Текилу санрайз».` at 23:09:51. Keep this as a regression case for a speaker prefix clipped at the left edge. At 23:08:58–23:08:59, a different caption produced a short fragment and a longer corrupted reading. The speaker correction applies to one continuously visible text when the known name variant resolves.

The signed local DMG passed checksum verification. The Swift suites and native integrations, including the English and Russian interfaces, ran to completion.

## Build 101 clipped speaker label

The build 100 playback check reproduced the live duplicate using `Лусия: Возьми мне «Текилу санрайз».` followed by `усия: Возьми мне «Текилу санрайз».` The lowercase prefix failed speaker parsing, so the gate admitted it as an unsigned subtitle with the prefix included in its text. The reader wrote two history entries and completed both playbacks.

The GTA VI colon-delimited parser now resolves the observed `усия:` prefix to `Лусия` before the gate compares subtitle text and speaker identity. The original OCR caption remains available. The corrected parser leaves a previously known label in control and only repairs this lowercase form in the GTA VI preset.

The playback integration check verifies the same original history ID and one completed playback in both orders, `Лусия` then `усия` and `усия` then `Лусия`. A new appearance after blank frames still creates a new occurrence. The parser check preserves capitalized `Усия` as a distinct label and leaves the lowercase reading unsigned in other presets.

The signed build 101 DMG passed checksum verification and the Swift and native English and Russian integration suites passed. After macOS authorized the rebuilt app, the game resumed capture using the saved GTA VI window selection. In the bar scene, 15 history entries were stored between 23:22:07 and 23:22:30 local time. The interface enabled Repeat after automatic playback completed. The specific clipped Lucia label was verified in the controlled test, and the live segment covered Jason, the guest and the bartender. A separate live repeat remains when OCR drops the colon in `Гость: Можно мне еще раз вот то, что я пила?`.

### Live latency and resource follow-up

The same build timed 19 live synthesis-path playbacks between 23:25:32 and 23:30:25. The elapsed time from capture of the confirming frame to the first buffer scheduled for playback had a median of 670 ms and a maximum of 5,338 ms. These logs cover the synthesis path. The app handles saved recordings through a separate path.

| Stage | Median | Range |
| --- | ---: | ---: |
| Confirmation frame to queue entry | 152 ms | 74–190 ms |
| Waiting for the previous audio and its place in the queue | 119 ms | 3–5,097 ms |
| Synthesis request to first PCM buffer | 218 ms | 87–3,348 ms |
| First PCM buffer to player scheduling | 10 ms | 1–31 ms |

At 23:29:36, 5,097 ms of a 5,338 ms wait elapsed in the queue, while the first PCM buffer took 87 ms. At 23:29:17, the first Silero line of the new capture session took 3,543 ms, including 3,348 ms to receive audio and 3 ms in the queue. The old Silero worker had exited during the earlier sample, and a different worker was present after capture resumed.

Two of the longest waits in the previous session align with separate synthesized events for `Только: как будете там, обязательно спросите Роба.` at 23:26:30.740 and 23:26:33.996. The same fragment was already visible in a complete Santino subtitle at 23:26:28.834. `Только` was treated as a speaker, and the two fragments waited 3,183 and 2,462 ms in the queue. The estimated enqueue times from the speech logs agree with the history times within 18 ms. The next session also played both the `Превосходный дивайн.` and corrected `Превосходный дизайн.` readings of the same opening to Rob's subtitle. In the earlier dialogue, 18 of 54 history entries had a matching imported recording by exact catalogue text. This is a catalogue lookup count, since history includes entries that the queue can skip.

From 23:27:16 to 23:28:41, the capture indicator was active and history was unchanged. The main app averaged 1.1% of one core and ReaderOCR used 0.0%. A process sample showed ReaderOCR blocked on a pipe read waiting for a request. The last and next history timestamps were 23:26:50 and 23:29:13. The next entries belonged to a new capture session, with a new OCR process. The log reported one OCR error and a retry near the start of that session. The earlier gap was observed upstream of recognition. The available logs do not identify where frame delivery stopped.

In the resumed sample from 23:29:49 to 23:30:43, 25 `top` intervals showed an average of 10.7% CPU for Subtitle Reader and 34.1% for ReaderOCR. Their highest simultaneous sum was 93.0%. Remote Play averaged 10.1% CPU and the Mac-wide GPU average was 57.8%, peaking at 62%. The top-reported footprints were 90–91 MiB for the app and 271–483 MiB for ReaderOCR. Silero had 800–924 MiB RSS in separate process samples. The interface showed live dialogue with a completed-playback Repeat control after the sample.

## Build 102 playback and window capture

The live Remote Play gate suppresses repeated readings when OCR removes the colon after a visible speaker label, clips the end of a line that was already read, or reads the visible suffix `Только, …` as a new speaker. The tests keep a genuine reply from a different speaker and a fresh appearance after a blank frame eligible for playback.

The app starts Silero before subtitle processing when preparing a saved game profile, opening the capture selector or starting capture. It respects memory pressure and releases the worker when capture stops. The per-profile **Library recordings only** setting skips prewarming and automatic synthesis, prefers an imported recording, and can also play a previously generated take that matches the line. Captions without a saved take stay in the history. A saved full line can play when OCR confirms an additional row and the earlier fragment lacked a recording. The timing log identifies the library and synthesis paths separately.

The window selector fits the live image to its actual aspect ratio, keeps both selection boxes in fractional coordinates during preview resizing and resolves the window again when starting capture. Transient preview frames with missing geometry are skipped. The cursor indicates drawing, moving the L2 box and resizing its corners. The app keeps the pointer out of the captured OCR pixels. The implementation uses the documented ScreenCaptureKit frame metadata and AppKit resize cursors. [ScreenCaptureKit sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos) · [AppKit cursors](https://developer.apple.com/documentation/appkit/nscursor)

A focused check used installed Silero with an unmatched subtitle and verified that the model worker stayed stopped in library-only mode. A native preview check changed the image aspect ratio and verified that the selection retained its original fractional position and extent.

### Game measurement after prewarming

An isolated Silero check submitted the same Russian line to two fresh workers. Audio arrived in 3,330 ms when submitted immediately and in 25 ms after the worker reported readiness. Preparing the second worker took 3,032 ms.

In GTA VI over Remote Play, build 102 started with the saved capture profile and automatic synthesis enabled. The first Silero request took 610 ms to produce audio and 812 ms from the confirming frame to scheduling. The corresponding first request in the build 101 observation took 3,348 ms to produce audio and 3,543 ms to scheduling. These observations covered different scenes.

| Playback route | Timed lines | Median to player | Slowest to player | Longest queue wait |
| --- | ---: | ---: | ---: | ---: |
| Synthesis path | 6 | 646 ms | 1,485 ms | 1,213 ms |
| Library recording | 8 | 341 ms | 1,183 ms | 886 ms |

The active CPU and GPU sample ran from 23:44:27 to 23:45:20 local time. CPU percentages are relative to one logical core. GPU usage covers the whole Mac.

| Process | Mean CPU | Peak CPU | Footprint |
| --- | ---: | ---: | ---: |
| Subtitle Reader | 11.4% | 45.7% | 63–83 MiB |
| ReaderOCR | 36.4% | 48.2% | 274–478 MiB |
| Subtitle Reader and ReaderOCR | 47.8% | 78.9% | |
| PS Remote Play | 9.2% | 10.1% | 57 MiB |

The Mac-wide GPU average was 61.7% and the peak was 65.0%. The corresponding build 101 dialogue sample averaged 44.9% CPU for the reader and OCR, peaked at 93.0%, and averaged 57.8% GPU. These samples describe their respective game scenes. The library-only behavior was verified separately using saved and missing entries. The live run kept automatic synthesis enabled.

A second, denser run from 23:47:23 to 23:48:27 recorded 23 playback events, comprising 22 through the synthesis path and one library playback. The median was 3,493 ms and the longest was 5,445 ms. In the longest event, Abe's `Да, ты замечательный малый. Молодец. Герой.` spent 5,022 ms in the queue and 219 ms waiting for its first audio buffer. The reader and OCR averaged a combined 84.3% CPU with a simultaneous peak of 104.8%. The app averaged 50.4%, the OCR worker 33.9% and Remote Play 8.4%. GPU averaged 61.7% and peaked at 83.0%. The earlier 1,485 ms result describes the lighter scene. Dense dialogue can still build a multi-second queue.

A short process sample after the dense run showed repeated installed-voice enumeration and filesystem checks below `VoiceProcess.availableSpeakers`. The stack sample identifies work in the reader, without assigning that method a share of the full minute's CPU.

## Build 104 game dialogue queue deadline

Build 102 serialized automatic speech and used an age trigger to trim the oldest part of a backlog. It retained a batch of recent lines without checking how long each had waited when the player became available. In the dense game sample, nine of 23 timed playbacks had waited at least three seconds. The median queue wait was 2,537 ms and the longest was 5,022 ms.

Build 104 expires waiting Game-mode dialogue three seconds from the timestamp of the confirming OCR frame. The queue monitor expires lines while an utterance is active. Selection checks the same deadline before starting the next item. When cast priority is enabled, waiting background speech yields and preceding dialogue is budgeted against all queued cast replies. The active utterance finishes, and skipped text remains in history. Highlighted objectives, manual replay and Movie mode keep their existing behavior. The `SpeechTiming` log counts deadline drops separately from playback starts.

The five-second case reproduced with the old queue and passed with the deadline. The queue, reading-mode, character-routing, subtitle replay and recorded OCR regressions passed. The native audio check ran with a long saved clip followed by one expired line and one fresh line. It completed only the long and fresh clips and retained all three subtitles in history. The staged DMG passed signing and checksum checks. The packaged app reopened the saved Game-mode profile. The updated help was verified in English and Russian with the same wording in build 103.

### Controlled comparison on the same dialogue

The existing Market fixture delivers ten subtitles in six seconds. Both runs used the same Russian cues and Silero worker. The test feeds confirmed subtitles directly to Reader, so the audio start timings cover queueing, synthesis and scheduling without screen capture or OCR.

| Build | Lines played | Cast replies | Median queue | Longest queue | Longest to audio scheduling |
| --- | ---: | ---: | ---: | ---: | ---: |
| 102 | 6 | 4/4 | 1,900 ms | 3,320 ms | 3,339 ms |
| 104 | 5 | 4/4 | 764 ms | 1,927 ms | 1,948 ms |

Build 104 skipped one additional background line in the Russian fixture. It played all four cast replies in English and Russian with both live synthesis and cached playback under critical memory pressure. All 23 lines in each language also played individually from cache under critical pressure with zero additional worker launches.

### GTA VI measurements after the queue change

On December 6, the packaged build resumed the saved Russian Game-mode capture from PS Remote Play after Screen Recording was granted to the local copy. Two live samples included the end of the gym tour and the changing-room exchange. The first sample included 11 CPU readings during the active exchange. The second full-minute sample also included gaps without dialogue.

| Window (local) | Dialogue playbacks | Deadline drops | Median queue | Longest queue | Median to audio scheduling | Longest to audio scheduling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 00:15:34–00:16:39 | 9 | 5 | 1,710 ms | 2,775 ms | 2,141 ms | 3,014 ms |
| 00:16:33–00:17:37 | 10 | 2 | 592 ms | 1,742 ms | 1,066 ms | 5,001 ms |
| Combined dialogue | 19 | 7 | 1,080 ms | 2,775 ms | 1,674 ms | 5,001 ms |

The overlapping six seconds contained no measured dialogue starts or deadline drops. Ten dialogue starts used synthesis and nine used the library. No measured dialogue waited three seconds in the queue. The slowest start was Lucia’s `Я тут первый день, еще не разобралась`. It waited 773 ms in the queue, then took 4,087 ms to produce the first VoxCPM2 buffer on its first observed use in the session. The next VoxCPM2 requests took 1,022 and 1,930 ms for the first buffer. Highlighted objectives remain outside the dialogue deadline. The longest objective queue wait was 9,347 ms in the second sample.

| Interval | Reader CPU mean / peak | OCR CPU mean / peak | Combined CPU mean / peak | Remote Play CPU mean / peak | Mac GPU mean / peak |
| --- | ---: | ---: | ---: | ---: | ---: |
| First sample, active exchange | 48.1% / 67.6% | 33.3% / 44.9% | 81.4% / 99.6% | 7.7% / 8.2% | 60.3% / 65% |
| First sample, full window | 22.9% / 67.6% | 32.7% / 44.9% | 55.6% / 99.6% | 8.0% / 9.5% | 61.5% / 66% |
| Second sample, full window | 17.2% / 60.6% | 34.2% / 48.2% | 51.4% / 90.8% | 8.3% / 9.6% | 63.8% / 87% |

CPU percentages are relative to one logical core. Combined peak uses the sum from the same sample. The build 102 live run had a 5,022 ms maximum dialogue queue and a combined CPU mean of 84.3% over its full minute. The scenes, time spent speaking and mix of saved and synthesized clips differ across builds. The Market fixture above controls for the subtitle input and voice.

## Build 105 VoxCPM2 warm-up

In build 104, capture prepared Silero. The first request routed to VoxCPM2 still had to start the worker and load the model. Build 105 starts VoxCPM2 ahead of capture when it can serve the active profile’s reading or character voices. Confirmed dialogue can extend its existing 60-second idle deadline, at most once every 15 seconds. The worker still expires after inactivity and unloads under memory pressure or when capture stops. A library-only profile skips speech warm-up.

The native test reproduced the missing warm-up on build 104 and verified warm-up for a character assignment, no extra launches for an unused backend or a library-only profile, extension during dialogue and release under pressure on build 105. Worker-lifetime, pressure, character-voice and profile-migration tests passed. The signed DMG passed verification and the packaged app opened the saved profile in the English and Russian interface.

The packaged VoxCPM2 worker synthesized the same line, `Я тут первый день, еще не разобралась.`, as the Russian female voice in four independent processes. Cold runs submitted the request immediately. Warm runs submitted after the worker signaled that model loading and its warm-up utterance were complete.

| Condition | Request to first PCM | Worker launch to ready |
| --- | ---: | ---: |
| Cold trial 1 | 3,552 ms | 2,757 ms |
| Cold trial 2 | 2,930 ms | 2,136 ms |
| Warm trial 1 | 807 ms | 2,138 ms |
| Warm trial 2 | 865 ms | 2,639 ms |

### Live GTA VI latency and load

Build 105 resumed the saved Russian Remote Play capture with both workers launched ahead of dialogue. The first actual VoxCPM2 synthesis in the session was Lucia’s `Ну, тут ты прав.` at 00:28:15 local time. The worker was already ready. The line took 128 ms from the confirming frame to enqueue, 4 ms in the queue, 593 ms for the first PCM buffer and 10 ms to schedule it, for 735 ms total. Build 104’s first observed comparison took 4,087 ms to produce VoxCPM2’s first buffer and 5,001 ms overall. These live samples used different lines. The same-line worker trials above isolate the warm-up effect.

The confirmed dense-dialogue window ran from 00:26:51 to 00:27:55. There were 20 dialogue starts, including 18 library recordings and two Silero synthesis starts. Median queue wait was 4 ms, with a maximum of 1,643 ms. Median time to audio scheduling was 350 ms, with a maximum of 2,103 ms. No line expired. VoxCPM2 was resident throughout this window. Its first live synthesis occurred 20 seconds later.

| Component | Mean CPU | Peak CPU | Footprint |
| --- | ---: | ---: | ---: |
| Subtitle Reader | 21.2% | 65.5% | 63–65 MiB |
| ReaderOCR | 43.2% | 54.2% | 265–491 MiB |
| Subtitle Reader and ReaderOCR | 64.3% | 100.8% | |
| Silero | 0.1% | 2.1% | 789–800 MiB |
| VoxCPM2, warm and idle | 0.0% | 0.0% | 2,940 MiB |
| Reader, OCR and both speech workers | 64.5% | 100.8% | |
| PS Remote Play | 10.4% | 12.2% | 56 MiB |

CPU is relative to one logical core and the combined peak uses the same sample. Mac-wide GPU usage averaged 64.4% and peaked at 68.0%. A follow-up minute from 00:28:25 to 00:29:29 captured the warm worker’s post-synthesis footprint of 2,886 MiB. Reader and OCR averaged 51.5% CPU and the Mac-wide GPU averaged 65.5%. Neither load window sampled actual VoxCPM2 synthesis, so the voice-worker figures describe the cost of keeping the model ready.

## Build 106 VoxCPM2 memory between exchanges

The VoxCPM2 worker reserves up to 512 MiB of reusable MLX buffers. Build 105 retained them after warm-up and between exchanges. Build 106 clears free buffers when VoxCPM2 has been ready or has finished generating for two seconds. A request within that gap cancels the scheduled trim so a burst can reuse its allocations. The existing control runs in the worker at the request boundary and leaves the model loaded. Capture prewarm, the separate model expiry deadline and memory-pressure handling continue to apply.

Four independent runs alternated the stock reserve and a trim at the same idle points. Each used the installed model and the same three Russian requests, in order. The first and third requests were `Ну, тут ты прав.` and the middle request was `Я тут первый день, еще не разобралась.`. The first request followed warm-up and a two-second pause. The second followed the first immediately. The third followed another two-second pause. Every matching utterance produced identical PCM.

| Idle state or playback stage | Stock reserve | After clearing free buffers |
| --- | ---: | ---: |
| Physical footprint after warm-up | 2,937–2,941 MiB | 2,445–2,448 MiB |
| Physical footprint after the exchange | 2,883–2,885 MiB | 2,371–2,372 MiB |
| First PCM after warm-up and pause | 362–363 ms | 443–474 ms |
| First PCM after the exchange and pause | 358–491 ms | 363–366 ms |

The earlier cold-worker trials in build 105 took 2,930–3,552 ms on the longer Russian sample. The current comparison keeps the model loaded in both conditions.

### Live GTA VI memory and playback

Build 106 resumed the saved Russian Remote Play capture. Sampling the worker’s physical footprint every 250 ms showed that the session’s first VoxCPM2 utterance started with the model ready at 2,445 MiB. The worker peaked at a sampled 3,482 MiB while synthesizing and returned to 2,372 MiB in the same process after the two-second idle trim. It was still at 2,372 MiB immediately before the next VoxCPM2 request, about 22 seconds later.

| Lucia’s line | Queue | First PCM | Confirmed frame to audio scheduling |
| --- | ---: | ---: | ---: |
| `Да, я тоже скучаю. Как там у вас дела?` | 893 ms | 1,272 ms | 2,307 ms |
| `А ты - моя. Обнимаю. Удачи.` | 4 ms | 1,416 ms | 1,531 ms |

Both requests logged the worker as ready. The live lines differ from the short build 105 example. The same-line measurements above isolate how much time clearing the free buffers adds after warm-up.

The active exchange ran from 00:40:35 to about 00:41:11. Across the two overlapping logs, 12 dialogue lines started and one expired. Ten used synthesis and two used the library. Median queue wait was 576 ms and the maximum was 1,554 ms. Subtitle Reader and OCR averaged 69.3% CPU across the 16 samples in the active exchange. Including both voice workers, the mean was 75.3% and the simultaneous peak was 108.3%. The 250 ms process sampler observed a VoxCPM2 footprint peak of 3,960 MiB during the second synthesis, followed by a return to 2,372 MiB.

The separate 00:40:49–00:41:53 window contains eight dialogue starts and quiet time after the exchange. In that window the reader, OCR and both workers averaged 57.6% CPU and peaked at 89.4%. VoxCPM2 averaged 1.5% CPU and peaked at 35.1%. The Mac-wide GPU averaged 63.8% and peaked at 80.0%. CPU percentages use one logical core as 100%.

## Build 107 OCR input reuse

A four-second sample of the build 106 ReaderOCR process showed Vision’s `VNCRImageReaderDetector` and the system’s TextRecognition pipeline. BGRA-to-420 conversion was the most frequent compute leaf visible in that sample. The sample includes waiting threads. It does not partition the helper’s CPU or the Mac’s GPU use by pipeline stage.

Build 107 keeps the existing BGRA pixels, row stride, orientation, accurate Vision request and language settings. The helper fills its existing pixel buffer from the pipe and replaces the buffer when the payload size changes. Reads still consume exactly the declared length. EOF and truncated messages fail before Vision can see a partial frame. The existing helper deadline and restart logic still apply.

The helper comparison used the same 120 BGRA crops at 8 Hz from a stored GTA VI recording, with each process warmed before measurement. None of those crops was byte-identical to its neighbor. Four passes in baseline, candidate, candidate, baseline order returned identical ordered OCR rows, including text, bounds and both confidence values. A separate IOSurface probe changed the recognized text on three frames and was excluded.

| Helper | OCR CPU over 120 crops | Total request wall time | Median request time |
| --- | ---: | ---: | ---: |
| Build 106 | 2.799–2.816 CPU s | 4.24–4.27 s | 38.6–38.9 ms |
| Build 107 | 2.718–2.742 CPU s | 4.21–4.23 s | 38.1–38.3 ms |

Mean helper CPU time fell by 2.8% on this workload. A separate 60-frame comparison fed both helpers through the same subtitle gate. Per-frame text, confidence, objectives and confirmed events, including speakers, were identical. These timings cover OCR request processing on recorded frames.

### Build 107 live GTA VI combat

On December 6, the installed 1.7.2 (107) app was already capturing PS Remote Play in Russian Game mode with the full GTA VI dubbing profile. The Remote Play window showed live combat. The reader displayed `Терро: Я прикрою, мама. Беги.` and later `Гадюка: Иди сюда, встань на виду... Делай, что я тебе скажу.` with capture active and Repeat available.

From 21:04:14 to 21:05:54 Tbilisi time, the system log recorded 40 first buffers scheduled for playback. Of the 36 dialogue starts, 21 used saved recordings and 15 used synthesis. Three dialogue entries expired in the Game-mode queue. The four objective starts used synthesis and remained eligible after the dialogue deadline.

| Playback kind | Starts | Confirming frame to audio scheduling, median / max | Queue wait, median / max |
| --- | ---: | ---: | ---: |
| Dialogue, all | 36 | 1,355 / 3,236 ms | 1,058 / 2,776 ms |
| Dialogue, saved recording | 21 | 1,323 / 2,880 ms | 1,029 / 2,658 ms |
| Dialogue, synthesis | 15 | 1,763 / 3,236 ms | 1,157 / 2,776 ms |
| Objective | 4 | 3,130 / 3,990 ms | 2,866 / 3,672 ms |

The longest dialogue start waited 2,776 ms in the queue and 320 ms for its first PCM buffer. The longest objective start waited 3,672 ms in the queue. The timing starts at the frame that confirmed the subtitle and ends when the first buffer is scheduled by the player. The session also logged one OCR read error at 20:59:27 and scheduled a retry. The same reader process logged the later playback starts.

The saved history exposed two OCR issues. At 21:05:26.797, the subtitle `Мия: Вот сюда, ага. Хоть отдышитесь сейчас.` included an extra OCR row `L1 ПИСТОЛЕТ GIRARDIES9`. At 21:05:28.832, history saved the same line with `отдымитесь`. Both entries aligned with playback starts when reconstructed enqueue times were compared with history, within 14 ms. At 21:06:29, `Незнакомка: [Ло-испански] Гнида!` and `Незнакомка: [По-испански) Гнида!` entered history 277 ms apart. Their estimated enqueue times aligned with separate synthesis and saved-recording starts within 14 ms. A clean spelling of the cue also appeared in history at 21:06:26.838, with a saved-recording start. The available observations leave open whether that earlier instance was a separate appearance in the game.

A later 30-second gameplay sample used 15 two-second `top` intervals. The reader averaged 13.7% CPU, ReaderOCR 32.1%, and their simultaneous sum averaged 45.8% and peaked at 70.3%. Remote Play averaged 9.6%. CPU percentages use one logical core as 100%. Mac-wide GPU utilization across 16 readings from 21:06:50 to 21:07:23 averaged 68.4% and peaked at 72%. These resource readings cover a later stretch of gameplay than the playback table.

## Build 108 combat subtitle filtering

The dialogue parser now recognizes `[Ло-испански]` as a damaged language cue before comparing consecutive readings. It preserves the raw caption in history, so the OCR evidence remains available. The same visible `Гнида!` confirms once through both cue readings. A different speaker and a fresh appearance after a gap still confirm separately.

In Game mode, a controller button followed by a Russian or English weapon label is excluded before selecting the subtitle column. The selector also checks rows assembled from separate Vision observations. The test uses the live `L1 ПИСТОЛЕТ GIRARDIES9` reading directly below Mia's subtitle, an English counterpart and a split button and label. Signed dialogue about a weapon still passes through the selector.

Both regression tests failed on build 107's code and passed with the fix. The native playback check fed the captured OCR strings through selection, confirmation and the reader. Both subtitles produced one history entry and one completed playback each. The weapon prompt stayed out of both entries. The complete Swift and native integration suite passed, including the English and Russian interface checks. All 28 Python checks passed. The packaged 1.7.2 (108) app passed deep signature verification and the DMG checksum passed.

The installed build reopened the saved Game-mode selection. macOS showed the earlier permission as enabled while rejecting capture for the updated app. After local authentication, removing the existing permission entry and adding the installed bundle restored access. The reader resumed the saved Russian Game-mode capture from PS Remote Play.

At 21:27:13–21:27:17 Tbilisi time, the live check recorded `Оставьте полицейский Impaler в тоннеле.` and `Выйдите из машины.` once each in history and matched them with two scheduled Silero starts. The interface displayed the latter line and enabled Repeat after playback. The live sample did not show the original weapon prompt or the damaged Spanish cue. Their end-to-end playback results come from the captured OCR strings above.

## Build 109 Ambrosia dialogue follow-up

The December 6 baseline used installed build 108 with the full Russian profile, Game mode and cast priority. The sample from 22:13:20 to 22:24:30 Tbilisi time covered the briefing, the race and the subsequent encounter. History contained 194 entries. The system log recorded 168 dialogue starts, including 100 from saved recordings and 68 from synthesis. It separately recorded eight objective starts and 25 dialogue entries expiring in the queue. A history entry represents a confirmed reading, and the timing log counts audio scheduled for playback.

| Scene | Dialogue starts | Saved / synthesized | Expired in queue | Confirming frame to audio scheduling, median / max |
| --- | ---: | ---: | ---: | ---: |
| Briefing, 22:13:20–22:15:25 | 41 | 4 / 37 | 3 | 1,487 / 3,487 ms |
| Drive and race, 22:15:29–22:18:34 | 43 | 25 / 18 | 10 | 1,412 / 4,461 ms |
| Encounter, 22:18:34–22:23:15 | 72 | 61 / 11 | 11 | 1,148 / 6,450 ms |
| Complete baseline window | 168 | 100 / 68 | 25 | 1,168 / 6,450 ms |
| After the pause, 22:25:30–22:34:30 | 110 | 56 / 54 | 12 | 918 / 4,128 ms |

Across the baseline, median dialogue queue wait was 828 ms and the maximum was 2,838 ms. The slowest line, `Билли: Мы в шоколаде. Прям не верится, что нам так свезло!`, waited 2,642 ms in the queue and 3,692 ms for Silero’s first buffer. The previous Silero synthesis was 71 seconds earlier. The last two library starts before this line logged the worker as unready, consistent with the 60-second idle deadline. At 22:14:29 Vision exceeded the warm worker deadline of five seconds. The reader replaced it and scheduled speech again at 22:14:31. A 30-second sample during the briefing had 15 two-second CPU intervals. Subtitle Reader and ReaderOCR averaged a combined 56.4% of one logical core, peaked at 93.2% and averaged 31.5% and 24.9% separately. Remote Play averaged 10.2%.

The scene yielded the following regressions for build 109.

- At 22:15:31, OCR read `Джей и Бриттни..` before the rest of the wrapped caption. The catalogue contained `Джей и Бриттни... Мы едем на позицию с видом на трассу. Вломитесь оттуда.` and an imported recording. Build 108 used synthesis. Build 109 looks for a unique catalogue match with the repaired ellipsis after trying the original typography. It uses the existing typography index and records the two-dot OCR caption in history.
- At 22:15:59–22:16:01, the wrapped `Джейсон: «Последний чаптер» и копы. | В Амброзий так заведено.` produced two extra history entries when the lower row disappeared, OCR read `чалтер`, and the full caption returned. The regression keeps one occurrence through this sequence and permits a new appearance or another speaker.
- At 22:17:44–22:17:46, `Зак Уайлдер` and lowercase `бак Уайлдер` produced extra readings of the announcer's visible caption, including a repeated synthesis start. The GTA VI preset now maps the observed variants to `Бак Уайлдер`. At 22:18:36, the lowercase `билли:` row was appended to the preceding guard line, and the clipped `илли:` reading entered history again. The preset recognizes both spellings as Billy and preserves the raw OCR caption. It also resolves the observed `Тусия:` reading to Lucia.
- At 22:16:55–22:17:02, `Тараньте гоночные машины.` was treated as dialogue and then appended to a nearby speaker's caption. The GTA VI Remote Play preset recognizes that bottom-row objective when its color highlight is absent. It queues the objective once and keeps it out of dialogue history.
- Silero now extends its existing idle deadline during confirmed gameplay dialogue, including stretches that use saved recordings. The existing 15-second warm-up rate limit, library-only behavior and memory-pressure behavior still apply.
- At 22:25:43 and 22:25:45, the embedded quotation marks in `Член «Последнего чаптера»:` prevented speaker parsing. One capture also put the entire label on its own row. Both forms now attach the following text to the speaker while preserving the line break in raw history. At 22:27:19–22:27:21, OCR also alternated `Последний чалтер:` and `Последний чаптер:` on the same captions. The GTA VI preset now resolves those observed labels to one speaker.
- At 22:33:40, the reader voiced `• ШТУРМОВАЯ ВИНТОВКА DUKE 556` as an unsigned line. The weapon filter now handles the Russian rifle qualifier as part of the HUD label. The selector test checks this exact prompt with and without adjacent dialogue.

After the pause, the build 108 history contained another 123 entries, and the log contained five objective starts alongside the dialogue in the table. The first post-pause Silero request took 3,884 ms to deliver audio. A pause longer than the 60-second idle deadline can still require a cold start. Later history from the active build 108 also showed the pickup prompts `• ОБОБРАТЬ` and `ВЗЯТЬ`. These appeared after the timing sample, so their audio route was unavailable.

The gate fixtures use the recorded OCR strings. The catalogue test and native playback check exercise the saved recording with the dropped ellipsis. The Swift and native integration suite passed, including the English and Russian interfaces. After the final Lucia-label and rifle-prompt rules were added, the gate and selector suites passed again. All 28 Python checks passed. The final DMG passed checksum validation and its mounted 1.7.2 (109) app passed deep signature verification. The live baseline continued using build 108 while gameplay was in progress.

## Vision and PaddleOCR v5 replay

The replay used 1,323 original-size 2480 × 400 crops at 5 Hz from two Remote Play recordings. The December 2 Halifax chase contains 1,263 frames and 81 annotated lines. The December 4 club sequence contains frames 190–249 and 14 lines, including three simultaneous speakers and wrapped dialogue. The first club line was already visible when the clip began. It uses frame 190 as the replay onset. The annotations include 638 frames with no target dialogue.

The benchmark ran on arm64 macOS 27.2.1. It used the app's bilingual Vision worker (`accurate`, English and Russian, language correction enabled, automatic language detection disabled), the current subtitle selector and the GTA VI confirmation gate. The Vision comparison uses one upright request per crop. This isolates the engines from the app's orientation and enhancement retries. PaddleOCR used the PP-OCRv5 mobile detector and the East Slavic mobile recognizer in RapidOCR 3.10.0 with ONNX Runtime 1.32.0 on CPU, four inference threads and a detector size limit of 2,560 pixels. A geometry adapter grouped adjacent Paddle fragments on the same row before sending them to the shared selector. [Detector configuration](https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_det/raw/main/inference.yml) · [Recognizer configuration](https://huggingface.co/PaddlePaddle/eslav_PP-OCRv5_mobile_rec/raw/main/inference.yml) · [ONNX recognizer export](https://huggingface.co/monkt/paddleocr-onnx/tree/e354f8b/languages/eslav)

The selective pass starts with Vision. It tries Paddle when Vision finishes within 115 ms and yields an unsigned or low-confidence reading, or when it yields an empty reading with visible edges within three frames of a signed reading. Highlighted objectives bypass the retry. The alternate must supply a speaker label. If both readings have labels, the existing overlap and stability checks control replacement. This rule used 47 retries (3.6% of frames) and accepted 16 alternate readings.

| Mode | Missed / 95 | Repeated | Unmatched confirmations | Confirmation latency p50 / p95 | Processing per frame p50 / p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Vision | 1 | 0 | 0 | 236.8 / 249.8 ms | 25.2 / 44.7 ms |
| PaddleOCR v5 | 6 | 27 | 5 | 315.0 / 762.7 ms | 68.7 / 139.0 ms |
| Vision with selective PaddleOCR v5 | 1 | 0 | 0 | 237.3 / 250.3 ms | 26.3 / 48.7 ms |

Confirmation latency starts at the first visible frame and uses the same 89 lines recognized in all three modes. The test measured each warm OCR request offline, then replayed the recorded durations on a 200 ms capture schedule with the selector and gate timings. Retries were charged both measured OCR durations serially. There were zero dropped frames in the simulation. This estimates warm capture-to-confirmation latency. It excludes live capture, concurrent OCR model load and audio scheduling.

The project scorer associates outputs with the visible reference by text similarity and counts later outputs for the same interval as repeats. Many Paddle outputs were clipped or had a damaged speaker prefix. With a stricter 25% character-edit threshold after punctuation normalization, it still missed the same six lines, with 14 close repeats and 18 unmatched confirmations. The three modes emitted zero confirmations on the 638 frames without annotated dialogue. Paddle missed six chase lines and confirmed all 14 club lines. It repeated 26 chase lines or fragments and one club line under the project scorer.

- All modes read the tourist's “Дорогуша, в чем дело?” on frame 718. It lasted a single sample and the confirmation gate did not emit it.
- At frame 228 in the club, Vision read only the second row of “Я усердно молился, и ты – ответ на мои молитвы.” Paddle supplied the complete text. The selective pass confirmed it on frame 229, one sample and 192 ms earlier than Vision. Across the two clips it confirmed three lines at least 150 ms earlier and recovered zero additional lines.
- Paddle dropped the club speaker label on frames 242–243. The gate confirmed “Привет, детка.” without a speaker and repeated it on frame 245 after the label reappeared. Vision and the selective pass each confirmed the second instance of the greeting once with the correct label.

Vision is the preferred default on these samples. The selective pass helped specific wrapped or weak readings. At the measured retry rate its overall coverage and latency were effectively the same as Vision alone. The standalone Paddle result applies to the tested CPU configuration and subtitle layout. The measurements cover Russian dialogue and signals from two recordings. English dialogue, cold start and concurrent live playback were outside the test.

The local harness, two annotation files, model and source checksums, raw OCR, replay logs and both scorings are in `test-frames/vision-paddle-v5/`. The three scorer unit tests passed and the stored logs reproduced the aggregate results.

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

**Release decision.** The relative improvement on the independent scene was exactly 0%, calculated as `1 − (1/145) / (1/145)`. The release threshold was 15%. The December 2 build therefore kept the 1.4.0 recognizer when adding bulk character settings. Evaluating processing under moderate and severe natural degradation still requires fresh gameplay footage showing both levels.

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

The experimental version is preserved under the local tag `archive/remote-play-ocr2-experiment`. Commit `23415e8` freezes the candidate source before the final measurements. Instructions and per-filter results are in `Tests/RemotePlay/fusion` at that tag.

The 50-frame drive to Peewees contained six events and 120 reference characters. With artificial downscaling to 32% and JPEG q25, standard 1.4.0 produced 11 errors in confirmed text, Remote Play 1.4.0 produced 10 and the candidate produced 7. All three confirmed six events and produced two duplicates. With clean input the error counts were 1/1/1, and at 52% resolution they were 0/0/0. These measurements used the development scene.

Combining two or three previously observed stable frames helped under heavy compression. Applying fusion to every frame at moderate compression lost a short line. The candidate therefore checks whether the history is suitable before retrying. Across 44 synthetic frames, seven events were confirmed on the same frames as in 1.4.0, including identical commands from different characters.

## Reproducing the tests

Run from the repository root. Set `clips` to the parent directory of the local scenes, each with a `frames/` subdirectory of consecutive cropped images. Set `annotations` to the matching TSV, for example `annotations=Tests/RemotePlay/annotations.tsv` for the [original scenes](../Tests/RemotePlay/annotations.tsv). The repository excludes the gameplay recordings.

### Baseline from the 1.4.0 tag

[build-replay.sh](../Tests/RemotePlay/build-replay.sh) builds `v140` from tag `v1.4.0`, then builds `candidate` and `ReaderOCR` from the checked-out source. The modes `v140-off` and `v140-remote` use the historical control. The mode `remote` uses the checkout. The [frame fusion experiment](#frame-fusion-experiment-after-140) is available only in the local archive. It is separate from this comparison.

```sh
work=$(mktemp -d)
bash Tests/RemotePlay/build-replay.sh "$work/bin" v1.4.0
python3 Tests/RemotePlay/measure.py "$work/bin" "$clips" "$work/results" party investment \
    --modes v140-off,v140-remote,remote
python3 Tests/RemotePlay/score.py party "$work/results"/party.*.jsonl --annotations "$annotations"
```

For the original frame fusion acceptance test, set aside independent scenes before tuning the candidate. Calculate aggregate CER by dividing the total edits by the total reference characters across those scenes. The minimum relative improvement is 15% of the standard 1.4.0 CER. Also compare missed short lines, speaker names, false events, duplicates and time to audio. If the baseline CER is zero, relative improvement is undefined.

### Historical comparison with version 1.3.0

The preparation step reads cropped JPEG or PNG files directly from each source directory. Set `raw` to the parent of the five directories below. The script creates the `frames/` layout used by the replay tool. For your own recordings, supply an annotation TSV with columns `scene`, `first`, `end`, `name`, `kind` and `text`. Specify the start and end of visibility as zero-based frame numbers. Use `dialogue` or `objective` for `kind`. The repository includes a synthetic frame generator for testing without game recordings.

```sh
work=$(mktemp -d)
python3 Tests/RemotePlay/prepare.py "$work/clips" \
    "$raw/driving" "$raw/backstage" "$raw/party" "$raw/driving-hud" "$raw/investment"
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

The short-line check generates its own frames and uses Apple Vision. It only needs the `candidate` and `ReaderOCR` executables from either build command above. You can skip the recording and annotation steps.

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
