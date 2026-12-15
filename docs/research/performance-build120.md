# Silero pause length and reply latency on builds 119 and 120

December 15, 2026 · Subtitle Reader 1.7.3 · Apple M5 Pro, 48 GiB

[Line measurements](performance-build120-events.csv) · [Earlier two-hour comparison](performance-build119.md)

**Build 120 started 33 of 38 matched overlapping replies sooner.** Median queue wait fell from 247 to 117 ms and median time to the first scheduled buffer fell from 422 to 320 ms. The two slowest exchanges still took over one second. Overall P95 was almost flat, rising by 3.5 ms. Under concurrent load, build 120 missed one short subtitle before it reached the audio player.

| Across four cycles | 119 | 120 |
| --- | ---: | ---: |
| Completed in order with expected voice, out of 196 | 196 | 195 |
| Extra starts, wrong voices, expired queue entries | 0 | 0 |
| New synthesis / prepared / cache | 83 / 15 / 98 | 90 / 8 / 97 |
| Skipped slots, out of 5,152 | 7 | 15 |
| Frames completed more than 125 ms after their slot | 134 | 119 |
| Vision passes | 5,480 | 5,479 |
| OCR errors | 0 | 0 |
| Silero launches | 1 | 1 |

### From the first visible frame to audio scheduling

| Matched population | Pairs | 119 median / P95, ms | 120 median / P95, ms | Earlier on 120 |
| --- | ---: | ---: | ---: | ---: |
| All timed lines | 190 | 171.1 / 581.1 | 137.7 / 584.6 | 123 |
| Live synthesis including early preparation | 96 | 207.8 / 615.4 | 187.4 / 611.5 | 64 |
| Cached playback | 94 | 120.2 / 528.0 | 112.0 / 415.7 | 59 |
| Overlapping replies | 38 | 422.2 / 1,654.0 | 320.2 / 1,513.9 | 33 |
| Queue wait only, overlapping replies | 38 | 247.4 / 1,454.1 | 116.6 / 1,313.0 | 34 |
| Other replies | 152 | 145.6 / 316.9 | 132.8 / 273.6 | 90 |
| Overlaps in cycles 3 and 4 | 20 | 388.2 / 1,652.8 | 211.7 / 1,509.7 | 19 |

For each overlapping reply we subtracted the 120 delay from the matched 119 delay. The median of these differences was 84.6 ms. Across all paired lines 14 starts exceeded 500 ms on 119 and 11 on 120. Seven exceeded one second on each build. First PCM to scheduling took a median 4.6 ms on 119 and 5.7 ms on 120. A faster median does not imply a faster start for every line.

In clip 1, line 2 started at a median 1,250 ms on 119 and 1,052 ms on 120 (four pairs). Line 11 started at 1,654 and 1,514 ms (three pairs). All seven starts improved. The queue alone still accounted for 869 and 1,313 ms respectively on 120. Shorter pauses cannot remove time spent speaking the words themselves.

### The unconfirmed subtitle

In cycle 2, clip 1, slot 154, build 120 read the full text of line 10 in one Vision pass. The result arrived 274 ms after the frame was due. There was no second pass and no confirmation. The driver skipped the next slot and the next processed frame already contained line 11. Both versions use the same [confirmation budget](../../Sources/SubtitleCapture.swift) of at most 156.25 ms for a late unsigned line at 8 Hz. The trace measures time from the scheduled frame, which can include earlier work. It does not isolate the duration of the first Vision call.

We excluded that line and its successor on both builds from the paired times. Otherwise line 11 would benefit from the missing recording. Excluding the entire affected scene gives the same direction, with 31/36 overlapping replies earlier and a median of 414 versus 313 ms. Cycles 3 and 4 completed 98/98 on each build under lighter load. The extra control below is separate from the four-cycle totals.

We then replayed only clip 1 twice per build, once with fresh synthesis and once with cached speech. This time 120 started five seconds before 119. Both completed 28/28 lines in order with the expected voices and processed every frame. Slot 154 received two passes and confirmation on every run. On 120 that took 60 and 93 ms from the scheduled frame. These reruns show that the short line can still play. The miss under load remains open.

| Clip 1 control | 119 live, ms | 120 live, ms | 119 cache, ms | 120 cache, ms |
| --- | ---: | ---: | ---: | ---: |
| Line 2 | 1,257 | 1,103 | 1,188 | 1,013 |
| Line 11 | 1,655 | 1,469 | 1,650 | 1,507 |

## What the player changes

The [streaming filter](../../Sources/SileroPauseFilter.swift) runs in [the player](../../Sources/SubtitleVoice.swift) after cache reads and writes. It processes automatic 24 kHz mono Silero dialogue in Game mode, including background lines, early preparations and ordinary cache hits. Audio has to be scheduled in advance, so this also affects lines that never overlap another subtitle. The trade-off is a shorter dramatic pause even in an unhurried scene. Movie mode, replay, objectives, auditions, explicitly selected or imported tracks and other speech engines retain their previous behavior. Playback still waits for the current voice to finish. The 2× limit and three-second queue deadline are unchanged.

- The player examines 5 ms windows of signed 16-bit samples. It preserves leading silence. Once a voice reaches a peak of at least 1,024, a window is quiet if its peak is at most 1% of the preceding peak, capped at 144. This amplitude test cannot distinguish every very soft sound from silence.
- An internal quiet interval of at least 160 ms becomes 125 ms. The player retains 60 ms beside each word and joins the edges with a 5 ms crossfade. For a quiet ending of at least 120 ms, it keeps 60 ms with a short fade. Shorter gaps remain intact.
- One line carries at most 3,840 quiet samples and a partial 120-sample window between packets. The remaining-time estimate accounts for samples already removed from a known recording. Stop and completion discard the filter. The disk format and keys stay the same.

We rendered two lines with the Russian Aidar voice and processed the same samples through the filter at 1×. The listening samples use a fixed 600 ms separator between the two excerpts. These durations do not include it.

| Line preceding a slow reply | Original, ms | Filtered, ms | Saved, ms |
| --- | ---: | ---: | ---: |
| Clip 1, line 1 | 3,000 | 2,670 | 330 |
| Clip 1, line 10 | 2,887.5 | 2,690 | 197.5 |

In a spot check of both versions at 1× and a fixed 1.96×, the words in both clips remained distinguishable and there was no obvious click at the joins. The faster samples used offline AVAudioUnitTimePitch rendering. The real player varies its speed as the queue changes.

## Comparison design

We recaptured four subtitled gameplay excerpts at 1080p from [clip 1](https://youtu.be/uWcy5yQ9wvc?t=727) (32 s), [clip 2](https://youtu.be/HGc7_joO3J0?t=2650) (25 s), [clip 3](https://youtu.be/xzBwLrp3IJI?t=964) (82 s) and [clip 4](https://youtu.be/s0Q0mG750yU?t=737) (22 s). We sampled the burned-in text, with the player controls and optional captions hidden. Both readers received the same 1,288 crops per cycle, replayed at 8 Hz and original speed. The 1,010 × 120 crop started at (358, 790) in a 1,726 × 971 viewport. The brief line at slot 154 of clip 1 used a reviewed sample about 45 ms before the target, inside the half-slot tolerance. Relative to the earlier capture, clip 1 line 2 and clip 3 line 27 first appeared one slot later, at 9 and 591.

Optimized readers ran concurrently on the same Mac, starting five seconds apart. Each had a separate disposable library, the same signed OCR executable, warmed Silero, Russian cast assignments, Game mode and the default 1.12× speed. We used the production recognition, subtitle gate, queue and audio playback code with temporary timestamps at scheduling, completion and expiry. The test driver skipped a frame when it fell more than one 125 ms interval behind. Odd cycles started with an empty speech cache. Even cycles reused the preceding recordings. Each reader saw 10 min 44 s of source material over four cycles. Other development work, particularly UI tests, extra speech fixtures and packaging, ran during portions of the comparison. The scheduling load varied.

Times start at the first sampled appearance and end at first buffer scheduling with output muted. They exclude transport, output hardware, acoustic onset and up to one sampling interval before the visible frame. The first line of clip 1 was already visible on entry. Its playback counts toward coverage only. We used the [same ten overlapping replies](performance-build117.md#overlapping-dialogue) on each pass. P95 uses nearest rank. The CSV records all expected lines, including any misses. A paired flag of 1 selects the latency comparison.

## Checks and limits

- [Signal tests](../../Tests/SileroPauseTests.swift) cover split packets down to one sample, a partial last window, leading silence, short pauses, low voices, isolated peaks, opposite-polarity edges and sample accounting.
- The [playback test](../../Tests/Integration/NextReply.swift) used two 150 ms tones separated by 1.2 s of silence. The player scheduled 425 ms on synthesis and on a Game cache hit, and 1,500 ms for manual replay and Movie mode. All four plays used one synthesis and the same byte-for-byte unchanged file.
- In the [bilingual fixture](../../Tests/Integration/VoiceScenePlayback.swift), the optimized 120 reader completed all five Station and eight Junction cues per language on both live and cached passes. In Market all four cast lines finished. Totals including background speech were 6/10 live in each language, 7/10 cached in Russian and 6/10 cached in English. Each language also completed all 23 cached recordings individually under simulated critical pressure without restarting Silero. The duration check now compares against playable PCM after filtering and verifies the raw sample count separately.
- A separate cold start remains a risk. With other tests running, the initial unoptimized 120 Station runs missed cue 2 in both languages. Optimized 119 also missed it in English. The first English buffer on that run took 5.91 s from submission. The second line expired at about 6.55 s and the first finished at 7.56 s. The optimized 120 reruns passed. Workloads differed, so these checks do not establish an improvement to cold startup.
- All 27 Swift suites, 14 integration programs including English and Russian window capture, and 30 Python tests passed across the final checks. Both the mounted app and local app reported 1.7.3 (120), compared equal and passed deep strict signature verification. The disk image passed checksum verification. SHA-256 was `6defef78a801a3c92408c89767485218c765b2db209fca9dddea225363491564`.

### Filter memory

A separate optimized process cycled through 11 locally generated Russian Silero recordings in 16,384-byte packets, with a new filter per line. Each output sample count plus removed samples equaled the input count. In the same process, a separate test fed one continuous silent gap between two 100 ms tones. Both tones survived intact, with 125 ms between them. The filter emitted no data during that long gap.

| Input per check | Mixed lines | Mixed input, s | Single gap, s | Peak footprint, MiB | Max RSS, MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Short | 29 | 60.45 | 60 | 3.53 | 7.45 |
| Long | 3,434 | 7,201.39 | 7,200 | 3.45 | 7.39 |

The measurements come from `/usr/bin/time -l` on separate invocations. Processing ran faster than real time. There was no visible increase in peak memory with duration. This checks only the filter, with no recognition, player or model resident. The [full two-hour run and leak checks](performance-build119.md#leaks-and-retained-memory) were on the previous build. This test does not address the identifiers retained by Vision.

These excerpts do not establish performance in a live PS Remote Play game. Completion checks confirm that audio drained. The two listening samples cannot establish intelligibility at peak speed across voices or validate every quiet consonant.
