# Playback speed and stray text in a live session, December 25, 2026

A player listened to build 1.7.7 (131) over PS Remote Play and asked whether it sped up speech too often. The session used live TeraTTSv2 Male 1 at the default 1.12× rate with volume at 130%. The timing log covered 62 replies.

## Crash on some widths

The reader closed twice during the evening, at 22:11:30 and 22:42:34. Both macOS reports stop in `CaptionOutline`, which marks thin bright strokes in groups of 64 pixels and skips the last eight. The second report shows a picture 1,476 pixels wide. Its last group starts inside the skipped margin, so the range ended before it began. The same happens at every width that is 1 to 7 pixels above a multiple of 64. The code came with 1.7.6. [A check of 198 widths](../../Tests/CaptionSamplerTests.swift) failed with the same error before the fix and passes after it.

The player saw it while moving and resizing the game window. We fed the capture code the frames of 1,221 window sizes with the player's saved regions, both during a live stream and with a new stream size. 117 of these sizes give a width that closed the old build. Build 131's sampler stopped with the same error. Build 132 went through all of them and then read a caption at each of five settled sizes. The frames were synthetic, not from a real window.

## Playback speed

Build 131 aimed to start the next reply 400 ms after its subtitle. When a reply was projected to wait a second, the current line jumped to 2× at once. It then slowed by 0.3 of the base rate per second, so the rest of the line stayed fast after the queue had cleared.

We replayed the saved subtitle times and recording lengths of the user's sessions through the queue and both versions of the pace control. The replay used a 50 ms step and a fixed delay before each line. It does not include recognition delays or the cold starts described below. The rate is the average over a whole line.

| Replay | Build | Lines above 1.3× | Above 1.5× | Above 1.75× | Wait, median | Wait, P90 | Expired |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| December 25 session, 313 lines, 0.4 s before each line | 131 | 23.7% | 18.6% | 8.0% | 0.50 s | 1.04 s | 1 |
| | 132 | 11.2% | 7.1% | 4.5% | 0.50 s | 1.68 s | 1 |
| The same lines, 1 s before each line | 131 | 52.3% | 35.6% | 26.1% | 1.45 s | 2.64 s | 7 |
| | 132 | 31.4% | 26.7% | 22.4% | 1.77 s | 2.84 s | 10 |
| Three live TeraTTSv2 sessions, 776 lines, 0.4 s | 131 | 41.2% | 35.6% | 22.8% | 0.50 s | 2.31 s | 48 |
| | 132 | 24.6% | 21.1% | 18.0% | 0.50 s | 2.30 s | 52 |
| Earlier sessions, 9,100 lines, 0.2 s | 131 | 35.1% | 28.5% | 15.4% | 0.30 s | 1.40 s | 226 |
| | 132 | 19.9% | 15.2% | 11.3% | 0.30 s | 1.64 s | 258 |

Build 132 allows a reply to start 1.25 s after its subtitle and calculates the rate that this requires. A lower limit of 1.8× or 1.6× also slows speech, but in the 9,100-line replay it raised the number of expired replies to 292 and 371. The new rule keeps the 2× limit for replies that are already late.

## Stray Latin text

At 22:20:43 the reader took `...NE NE NE` for an English line and sent it to the English VoxCPM2 voice. The first sound came after 5.3 s, the recording lasted 15.4 s, and 10 replies expired behind it. The histories hold 9,921 Russian lines and 83 detected as English. The new rule skips 65 of the 83: shop signs, brand names and misread letters. Fifteen go to the Russian voice: lines with foreign words, control hints, and exclamations such as «А-а-а!» that Vision read entirely in Latin letters. Three came at the very start of a session, before the rule applies.

The skipped lines include three that a character may have said: `Bce!`, `Puta….` and `Nice`. The first came before build 124, which already reads it as «Все!». With an imported Russian subtitle file, exact matches such as `Puta...` are spoken.

## Cold TeraTTSv2

Saved recordings covered about 57 s of dialogue, so the worker unloaded while the conversation continued. The next new line waited 4.7 s and delayed the one behind it. An earlier start in the same session took 4.4 s. Confirmed dialogue now extends the idle time of a selected TeraTTSv2 voice every 15 s. The worker used about 1.9 GB in this session. During a memory warning, only its own speech keeps it loaded, as before.

[Queue and pace](../../Sources/SubtitleQueue.swift) · [Queue tests](../../Tests/SubtitleQueueTests.swift) · [Warmup check](../../Tests/Integration/CaptureVoiceWarmup.swift)

These results come from replays and tests. Nobody has listened to build 132 in the game yet.
