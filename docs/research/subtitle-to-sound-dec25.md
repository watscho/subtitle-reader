# From a visible subtitle to its voice

December 25, 2026 · Source released as 1.7.6 (127), compared with the source before the change · Apple M5 Pro, 48 GiB · warm Silero, normal memory pressure

[Line timings](subtitle-to-sound-dec25-events.csv) · [Test program](../../Tests/Integration/Live/SubtitleToSound.swift) · [How recognition works](../remote-play-ocr.md#how-recognition-works)

**The median time from the first visible frame of a subtitle to its first audible sample fell from 329 to 191 ms for separate lines, and from 775 to 539 ms in fast exchanges.** All 124 captions were recognized and spoken once after the change. Before it, one caption visible for 67 ms was missed and one line was spoken twice.

## Method

The test shows a video in its own window and runs the app's ScreenCaptureKit stream, Vision helper, confirmation, queue, Silero worker and audio graph. The display, capture and audio times share one clock. A line starts when the display shows its first frame and ends at the first audible sample at the mixer output. The output device adds 1.2 ms on this Mac and is not included. Earlier reports ended at scheduling, so their numbers are lower and cannot be compared with these.

| Source | Captions | Content |
| --- | ---: | --- |
| `uWcy5yQ9wvc` from 12:07, 32 s | 14 | Unsigned Russian cutscene captions, up to two rows |
| `HGc7_joO3J0` from 44:10, 25 s | 2 | Russian gameplay captions with names |
| `xzBwLrp3IJI` from 16:04, 82 s | 28 | Russian dialogue with names, three voices |
| Generated clip, Russian and English | 40 each | Ordinary, wrapped, brief, fading and overlapping captions over a moving scene |

The three excerpts are GTA VI videos with frame-exact caption times. The recordings stay local. PS Remote Play itself, its network and its video decoder are outside this test.

## Results

Time in ms, median / P95 / maximum. Separate lines start in silence. Fast lines arrive while another line is playing.

| Source | Separate, before | Separate, after | Fast, before | Fast, after |
| --- | ---: | ---: | ---: | ---: |
| `uWcy5yQ9wvc` | 417 / 480 / 480 | 199 / 478 / 478 | 503 / 964 / 964 | 565 / 1,321 / 1,321 |
| `HGc7_joO3J0` | 324 / 364 / 364 | 250 / 289 / 289 | – | – |
| `xzBwLrp3IJI` | 336 / 451 / 1,078 | 189 / 323 / 333 | 347 / 460 / 460 | 166 / 369 / 369 |
| Generated, Russian | 319 / 418 / 435 | 194 / 257 / 270 | 838 / 1,278 / 1,278 | 610 / 831 / 831 |
| Generated, English | 316 / 517 / 832 | 181 / 402 / 597 | 916 / 1,360 / 1,360 | 551 / 753 / 753 |
| **All** | **329 / 466 / 1,078** | **191 / 333 / 597** | **775 / 1,278 / 1,360** | **539 / 903 / 1,321** |

The fast group of the first excerpt has four lines. One of them now follows the recovered 67 ms caption and waits for its speech. The first excerpt was measured twice before the change with medians of 412 and 417 ms.

Without the Remote Play option, separate lines of the first excerpt went from 501 / 780 / 780 to 246 / 451 / 451 ms. Both versions missed the 67 ms caption and read «Все!» as Latin “Bce!”, which only the Remote Play option corrects.

### Where the time went

| Stage, separate lines | Before | After |
| --- | ---: | ---: |
| Wait for a frame to read | 50 / 105 / 111 | 2 / 19 / 21 |
| Recognition and confirmation | 88 / 205 / 547 | 114 / 214 / 379 |
| Queue | 1 / 4 / 942 | 1 / 2 / 4 |
| First speech data from Silero | 28 / 55 / 85 | 28 / 97 / 370 |
| Scheduling | 5 / 10 / 10 | 0 / 0 / 0 |
| Audio graph | 136 / 170 / 173 | 32 / 67 / 71 |

- **Frame choice.** Reading at a fixed 8 Hz reached a new caption 50 ms late at the median. The stream now delivers 30 frames a second and the first frame with new text is read at once. The confirming read follows 60 ms later. Recognition takes 26 ms longer at the median, probably because the very first frame of a caption is softer after video compression and more often needs the second read.
- **Audio.** `AVAudioUnitTimePitch` outputs sound 75–85 ms after it receives it and reports no latency through `AVAudioEngine`. Every line that followed a pause lost this time. The app now hosts the same Apple unit directly and runs it through its delay at the start of a line. An offline test finds the first sample within 5 ms at speeds from 1.0 to 1.75×.

## Errors found by the test

- **Repeated line.** Vision alternated between «Мэнди» and «Манди» while «Знаю, ч-что врешь...» stayed on screen, and the second name started the line again. The observed pair now counts as one speaker during continuous display.
- **Split caption.** The box of a short last word such as “ask.” can be only 0.36 as high as the row above. The row selector sometimes kept this word alone. With two reads 60 ms apart, an intermediate version spoke it separately. The last word now stays with its caption.
- **Typed text.** Reads 60 ms apart differ by only a letter or two when a game types its captions. A reading that only extends the previous one no longer confirms it.

## Load

| | Before | After |
| --- | ---: | ---: |
| Frames captured in the 82 s excerpt | 661 | 2,441 |
| Vision passes in all five sources | 2,603 | 2,738 |
| Vision helper, share of one core | 14.6–18.4% | 17.9–20.7% |
| `replayd` CPU time in the 82 s excerpt | 0.38 s | 0.99 s |
| WindowServer CPU time in the 82 s excerpt, all apps | 39 s | 40 s |

Extra reads are limited to four a second, so a flashing picture cannot raise the load without bound. The app's own process rose from 4.3–5.9% to 5.7–7.4% of one core, including drawing the test video.

## Limits

- Live PS Remote Play and a two-hour session have not been measured with this change.
- Under a memory warning macOS makes the reader release Silero, and starting it again takes about 2.7 s. The test holds normal pressure to measure the rest.
- Captions that wait for the previous speech still take 0.4–1.3 s. This time is the remaining speech.

## Repeat the test

```sh
bash Tests/Integration/check-subtitle-latency.sh <output directory>
```

It needs the Silero voices, an unlocked desktop and about 75 seconds per language. It captures only its own window and does not need Screen Recording access. Set `SUBTITLE_TEST_LATENCY_CLIP` and `SUBTITLE_TEST_LATENCY_CUES` to use local footage with a table of its captions.
