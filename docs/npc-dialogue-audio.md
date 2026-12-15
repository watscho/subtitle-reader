# NPC conversations in GTA, December 2, 2026

This report covers the December 2 recordings. See [Game mode](game-mode.md#mix-foreground-and-background-voices) for current L2 routing and [adjacent reply tests](research/performance-build122.md) for later changes to Silero playback.

In the 2:21 screen recording made at 14:39:12, the player speaks to a group of tourists, then to a female tourist, and finally to local residents. The interaction prompts are visible. From the player’s perspective, the selected NPC’s reply is foreground speech, even when the subtitle uses a generic speaker name.

## What the L2 prompt shows

We checked the lower-right corner at 0.1 s intervals. At about 00:01.9 the × action button lights up, and “Ага, ладно…” appears at 00:02.10. At 00:08.0 the □ next to “Разозлить” (antagonize) lights up. The actions then dim, and Lucia’s “И ты это стерпишь?” appears at 00:08.40. The target name “Туристы” (Tourists) and the L2 icon stay on screen through both transitions. In these two cases, the action highlight marks when the player addresses the NPC.

At 01:38.40 the target reads “Местные жители” (Locals) as “Мы с тобой знакомы?” (“Do we know each other?”) appears. The panel disappears by 01:38.7 and reappears at 01:39.3. At 00:42.05 the female tourist’s line begins while the panel is hidden. The MOV records the screen and audio. The controller is connected to the PlayStation, so build 34 reads the target name from the game image.

## Speaker name and volume

In Game mode with the GTA VI profile, click **Window…** and select the Remote Play window. The name region appears in the lower-right corner of the preview. Enable L2 next to **Start reading** and adjust the region before starting. L2 starts off each time you select a new window. With it off, characters set to **Auto** use normal volume. The profile remembers the region and the last confirmed L2 setting for the **Start** button.

When Reader first recognizes a line with a speaker label, it compares the name in the L2 region with the subtitle name in the same frame. A match gives that line foreground volume and preserves the character’s assigned voice. Other passersby set to **Auto** use background volume. GTA story characters and characters explicitly set to **Foreground** keep their priority. **Muted** characters stay silent.

Across 706 saved subtitle OCR results at 5 Hz, Reader checked the second region 42 times. The names matched on 24 of the 42 lines. At 00:42.20 the female tourist had no match while the prompt was hidden. Her name matched at 00:46.20 and 00:50.80. At 01:27.60, with Locals selected, her line played at background volume. Two people sharing a game label are indistinguishable by name.

The following test used build 34. Disabling the second region in that build restored the older background-volume rule for locals. As of build 36, **Auto** uses foreground volume when L2 is off.

A test window replayed two segments at 20 frames/s. Reader captured it through ScreenCaptureKit at 8 Hz. The test profile used 100% foreground volume and 25% background volume. The log recorded the role when each line entered the queue and the gain and filter state when the player received the first buffer. The test mixer output was muted.

| Test of “Мы с тобой знакомы?” at 01:38.40 | Level at player | First visible frame to first audio buffer |
| --- | --- | --- |
| Original recording, “Местные жители” next to L2 | Foreground, 0 dB | 0.491 s |
| Same scene, empty name region | Background, −12.04 dB | 0.501 s |
| Same scene, “Туристы” label | Background, −12.04 dB | 0.518 s |
| Second region disabled | Background, −12.04 dB | 0.508 s |
| Name matched, character set to Muted | Only Lucia’s next line entered the queue | — |

In repeat runs, the question reached the player in 0.527 s with a wide region and in 0.500 s with a region tight around the name. All three runs played it at foreground volume.

All six lines reached the player in the 01:22.00–01:32.10 segment. Three lines from the locals, including “Йоу” and “Хм, ага”, and both of Lucia’s lines played at foreground volume. The female tourist’s “Нет! Нет!” used her assigned voice. With another target selected, it played at background volume with the 3.2 kHz filter. In the segment with the question, hiding and restoring the label caused no repeat playback.

## Lucia’s reply after the duplicate fix

Local build 1.4.0 (33.9) recognizes a previously spoken multiline subtitle when OCR temporarily loses an internal line of text. The speaker, first line and last line must match, and the remaining internal lines must occur in their original order. We checked this change on the NPC’s “Ты как со мной разговариваешь?” and Lucia’s next reply, “Ладно. Значит… я была права” (“Okay. So… I was right”).

| Three window-capture runs per version | Before | After |
| --- | ---: | ---: |
| Appearance of Lucia’s reply to first audio buffer, s | 6.384 / 6.193 / 6.190 | 0.418 / 0.473 / 0.348 |
| Median latency, s | 6.193 | 0.418 |
| Median wait from queueing Lucia’s reply to voice request, s | 5.857 | 0.006 |
| Playbacks of the affected NPC line per run | 3 (full, shortened, full) | 1 (full) |

The median improvement was **5.775 s**. All seven game lines reached the player in their original order in the runs with the fix. Comparing the filters across the full sequence of 706 saved OCR results at 5 Hz showed exactly four changes. The duplicate events at 121.0, 121.4, 122.6 and 123.0 s disappeared.

The window test used 01:56–02:16 of the MOV. Frames were sampled at 20 Hz using `fps=20:start_time=0:round=up,crop=2480:400:560:1680`. The window displayed all 400 frames in every run. Lucia’s reply first appears in frame 180, immediately after frame 179. We measured from the actual display of frame 180 to delivery of the reply’s first buffer to the player. Both versions captured the window in Remote Play mode at 8 Hz after warm-up, with an empty queue at the start of the scene. They used the same test profile, VoiceDesign 1.7B at 1.25×, and zero volume. The run order was before, after, after, before, before, after. In the original game recording the reply became audible after 4.38 s, and the NPC spoke the full line twice. The harness also played the shortened version, so the recording is a separate observation.

## Why the selected NPC sounds quiet

The saved GTA VI profile used 100% foreground volume and 25% background volume with main character priority enabled. The detected “Местные жители” entry had no assigned voice, so the automatic rule selected background playback. This attenuated the line by about 12 dB and applied a 3.2 kHz low-pass filter. The rule used the NPC’s subtitle label and profile settings. It had no input for the player’s action to start a conversation.

At 01:39, “Мы с тобой знакомы?” averaged −34.8 dBFS RMS. Lucia’s reply at 01:42 averaged −20.4 dBFS RMS. The 14.4 dB difference includes the effects of both the voices and the lines they spoke. To check the effect of routing, open **Characters** and set “Местные жители” to **Foreground**. This affects every line with that label in the active profile.

In the same profile, “Туристка” (the female tourist) was approved, had VoxCPM2 assigned and had no explicit background setting. The profile rules placed her in the foreground. Her “Думаешь, мне обидно?” at 00:44 measured −41.8 dBFS RMS, while Lucia’s “Остынь!” at 00:55 measured −25.6 dBFS RMS. Comparing the assigned and main voices on the same text at the same volume isolates differences in synthesis level. We read the settings after gameplay. The log did not identify the voice process used for that particular recording.

## Comparing the tourist’s voice with the main voice

In the build 36 GTA VI profile, the female tourist used the female VoxCPM2 voice and the main Russian voice was female VoiceDesign 1.7B. We gave each installed synthesizer the lines in isolation with Game mode pause handling. Both used fixed seed 42. We played their PCM offline through the same AVAudioEngine chain as Reader at 100% foreground volume and 1.15× speed, with the background filter off. To trim leading and trailing silence, we used 10 ms windows, a threshold of −60 dBFS RMS and a 50 ms margin. The table reports the integrated loudness of the mono files.

| Text | VoxCPM2, LUFS | VoiceDesign, LUFS | How much quieter VoxCPM2 was, LU |
| --- | ---: | ---: | ---: |
| “Думаешь, мне обидно?” alone | −35.91 | −16.68 | 19.23 |
| “Думаешь, мне обидно? Думаешь, я какая-то снежинка?” in full | −38.93 | −18.68 | 20.25 |
| “У меня кожа такая прочная, что вакцины ничего сделать не могут” | −34.55 | −13.54 | 21.01 |
| “Остынь! Смешно ведь было, правда?” | −27.56 | −22.01 | 5.55 |

For the full tourist line, the gap was already 19.94 LU in the synthesizers’ raw PCM. At their saved profile speeds (1.15× and 1.25× respectively), the gap after processing was 20.14 LU. For comparison with the MOV, we used the same two **different** lines heard in the game, the tourist’s full line and the main voice’s “Остынь!”. At profile speeds the gap was 16.31 dB RMS, compared with 16.2 dB RMS in the recording. The choice of voices and text reproduced that difference at foreground volume.

In a separate copy of the voice process, we changed only the VoxCPM2 delivery instruction from quiet to normal conversation. Loudness rose 12.64 LU on the full line and 1.38 LU on the first question in isolation. It fell 0.18 LU on the line about skin. The effect depends on the text. With normal delivery, “Остынь!” reached a true peak of −1.08 dBTP.

In the local file `build/voice-comparison/tourist-comparison.wav`, the original tourist voice starts at 0.00 s, the main voice at 3.92 s, and the same tourist samples boosted by 20.25 dB at 8.31 s. The gain adjustment applies only to the third segment for listening comparison.

## Delay until speech becomes audible

The table compares the first visible frame with the onset of the matching Russian line on the MOV audio track. Times are rounded to 0.01 s for comparison against the timeline. We checked the image at 0.05 s intervals.

| Text or opening words in the recording | First visible, s | Speech onset, s | Delay, s |
| --- | ---: | ---: | ---: |
| Ага, ладно… | 2.10 | 2.80 | 0.70 |
| И ты это стерпишь? | 8.40 | 8.99 | 0.59 |
| Ты на моей земле! | 13.25 | 17.46 | 4.21 |
| Завязывай тусоваться с этим челом… | 18.75 | 24.27 | 5.52 |
| Думаешь, мне обидно? | 42.05 | 44.17 | 2.12 |
| Зайка, я всю жизнь запекаюсь… | 46.15 | 48.53 | 2.38 |
| У меня кожа такая прочная… | 50.65 | 52.46 | 1.81 |
| Остынь! Смешно ведь было, правда? | 53.75 | 55.58 | 1.83 |
| Эй, какого хрена? | 82.70 | 83.42 | 0.72 |
| Мы с тобой знакомы? | 98.40 | 99.28 | 0.88 |
| Ага, может… | 100.80 | 101.62 | 0.82 |
| Все, народ, пошли отсюда уже | 113.55 | 114.23 | 0.68 |
| Ты как со мной разговариваешь? | 119.70 | 120.46 | 0.76 |
| Ладно. Значит… я была права | 125.00 | 129.38 | 4.38 |
| Ты злишься, потому что я права | 129.40 | 131.17 | 1.77 |
| Иди на хер! | 131.85 | 133.74 | 1.89 |

The median for these 16 matched lines was about 1.8 s. Five exceeded 2 s. The sample covers all three conversations and excludes the start of the recording and several short overlapping lines. The MOV measures total delay. A breakdown by capture, queueing and synthesis requires a log from the same session.

## Duplicate speech and intelligibility

- **01:59.70–02:09.** A single subtitle, “Ты как со мной разговариваешь? … Килограмм?”, stays on screen. The full line plays at 02:00.46 and again at 02:05.12. We transcribed both clips separately from the audio. The second copy occupies nearly four seconds while Lucia’s next line is already visible. Running the current OCR locally on these frames at 5 Hz reproduced the transition from the full text to a version missing the middle line and back. This sequence provides a test case for duplicate suppression. The original app capture rate is unknown from the MOV.
- **00:48.53.** The transcript reads “Зайка, я всю жизнь запекаюсь под солнцем Леониды” on both the full track and the isolated clip. The spelling of the place name Leonida matches the subtitle. The transcript gives no indication of which syllable was stressed.
- **00:52.46.** Both the subtitle and the repeated OCR correctly start with “У меня кожа такая прочная…”. Transcription of the full track gave “Это же такая прочная…”. Transcription of the isolated, level-matched clip gave “Матюша, такая прочная…”. Both captured the ending about vaccines correctly. The opening is a candidate for a listening comparison between VoxCPM2 and another voice. The transcription differences alone leave the pronunciation unresolved.
- **Around 01:35.** The word “тебе” occurs twice in the game text “Дым тебе помогает тебе снять стресс?”. The voice read the subtitle verbatim.

We used local Whisper set to Russian. FFmpeg extracted frames with `fps=20:start_time=0:round=up,crop=2480:400:560:1680`. We marked audio onset using 10 ms RMS windows at a −60 dBFS threshold, aligned to the starting AAC presentation timestamp (+7.5 ms). Individual line levels use the original decoded signal before normalization and include pauses within each line. Timbre and pause duration both affect these levels. The two channels matched after decoding to 16 kHz PCM. The MOV mixes the game and Reader on a single audio track.

## Lucia’s reply in rapid dialogue

In the December 2 recording, “Завязывай тусоваться с этим челом…” (“Stop hanging out with that guy…”) appears at 00:18.75 and becomes audible at 00:24.27. One build 36 replay with the saved regions showed a similar delay. The line spent 0.36 s getting from screen to queue, another 4.91 s waiting for synthesis, and 0.13 s waiting for the first PCM. The tourists’ queued lines accounted for most of the delay. Several names matched the L2 target, so those lines were already playing at foreground volume. In a separate build 36 run with a long OCR pause, Reader confirmed Lucia’s line but the queue dropped it before playback.

With priority enabled, build 37 accounts for the time remaining before a reply should play. When the current line finishes, Reader estimates the duration of queued lines ahead of a GTA story character or a character explicitly set to **Foreground**. The target wait is 3 s from observation of the confirming frame. The calculation uses the selected speed, estimated line lengths and about 0.13 s to start each voice, based on warmed-up VoiceDesign measurements. Reader preserves mission objectives and, where possible, keeps the lines closest to the reply in their original order. The rule protects a line until it is 6 s old. After two seconds with no dialogue, the usual queue cleanup still applies. Voice and volume selection follow the existing rules.

### Window capture and playback test

An AppKit window replayed the first 30 s of the same MOV at 20 frames/s. Using a copy of the GTA profile, Reader captured the window through its standard ScreenCaptureKit path in Remote Play mode at 8 Hz, with L2 name recognition and warmed-up VoiceDesign 1.7B at 1.25×. We verified subtitle onset against adjacent source frames. Latency runs from the actual display of frame 375 to delivery of the first PCM buffer to the player. The output mixer was muted, and both synthesis and playback ran to completion. The original MOV timing ends when sound becomes audible.

| Version and subtitle region | Time to player, s | Confirmed / spoken in 30 s |
| --- | --- | --- |
| 36, 2480 × 400 pixel control region, five runs | 5.60 / 2.75 / 2.57 / 2.76 / 3.03. Median 2.76 | 16 / 13 in four runs, 16 / 12 in one |
| Experimental queue rule, same region, three runs | 2.65 / 1.77 / 1.92. Median 1.92 | 16 / 13, 16 / 13, 16 / 12 |
| Final build 37 code, control region | 2.57 | 16 / 13 |
| Final build 37 code, both regions from saved profile | 2.60 | 15 / 12 |

Both final runs played all five of Lucia’s lines. With the saved regions, the target line entered the queue 0.34 s after it appeared. The model request started at 2.49 s and the first PCM arrived at 2.59 s. In both cases the queue skipped three confirmed tourist lines, “Ты на моей…”, “Нам, э-э…” and “Не, что мне…”. OCR missed the single-frame subtitle “Божечки…” in both final runs. With the saved regions it also missed the first subtitle, which was visible for about 0.55 s. Both runs preserved Lucia’s five replies in this scene. The older build also reached 2.57 s in one control run. Estimating rare long waits in other scenes requires a longer series.

We separately tested synthesizing the next voice in advance. Across three runs with the original queue rules, the median was 3.15 s, compared with 2.75 s in three comparable build 36 runs. Advance synthesis lost “Расслабься!” every time. Build 37 adopted only the queue change.

## The tourist’s diction in build 38

At 00:50.65 the subtitle “У меня кожа такая прочная, что вакцины ничего сделать не могут” appeared. Vision read it in full. Local Whisper transcribed the isolated MOV audio (speech onset 00:52.46) as “Матюша, такая прочная…”. A fresh reading by the previous female Russian VoxCPM2 voice produced the same error without game audio. After switching to a tested Russian voice description, Whisper recovered all 11 words. The VoiceDesign control also produced an exact match on the same text.

Build 38 gives female Russian VoxCPM2 a warm conversational delivery with clear articulation and a moderate pace. This shared voice setting affects other characters assigned to it. Synthesis uses the original game text. We tested two English prompts requesting clearer diction and two Russian delivery prompts. With both English prompts, Whisper heard “тоже” instead of “кожа” (skin) in the target line. Adding an explicit stress mark in “ко́жа” also worsened the transcripts of several control lines. The selected Russian prompt produced the exact opening “У меня кожа…” and preserved the question “Думаешь, мне обидно?”.

| Female Russian VoxCPM2 test | Exact line matches, 37 → 38 | Word edits, 37 → 38 |
| --- | ---: | ---: |
| 7 lines used to select the prompt, 47 words | 4 → 5 | 6 → 3 |
| 6 short control lines, 24 words | 1 → 5 | 17 → 1 |
| 10 additional lines from the recording, 59 words | 8 → 8 | 3 → 2 |
| Total, 23 lines and 130 words | 13 → 18 | 26 → 6 |

We synthesized the text verbatim with seed 42. Each version went through the offline AVAudioEngine playback chain at 1.15×. We used constant gain to reach −26 LUFS and transcribed each 16 kHz file separately in local Whisper with the language set to ru. Word edit distance ignores case, punctuation and the distinction between е and ё. Whisper can insert extra words on short, quiet lines. On the earlier voice’s “У меня кожа чувствительная”, it repeated “Я не буду” several times, which accounts for one sample’s large contribution to the total. One of the ten additional samples regressed. The new voice’s transcript added “А” before “Ладно. Значит…”. The measurements compare intelligibility for this recognizer. Original and synthesized clips accompany the report for listening to the intonation.

For both versions of the VoxCPM2 voice, Whisper transcribed “Зайка, я всю жизнь запекаюсь под солнцем Леониды” without word differences. Rockstar’s Russian press release confirms the spelling of Leonida and leaves the stress unmarked. The accompanying audio includes the full line for listening comparison. [Russian spelling from Rockstar Games](https://www.rockstargames.com/ru/newswire/article/39akk424a9oo53/grand-theft-auto-vi-now-available)

Each file plays the game recording, then build 38 female VoxCPM2 at 1.15×, then female VoiceDesign at 1.25×. We used constant gain to match all six clips to −24 LUFS within 0.02 LU. Versions are separated by 0.55 s of silence. For both lines, the new VoxCPM2 audio from the packaged voice process matched the tested samples byte for byte.

- “У меня кожа…” starts at 0.00, 3.13 and 6.38 s in the local file `build/voice-comparison/gta-skin-38.wav`.
- “Под солнцем Леониды” starts at 0.00, 3.43 and 6.94 s in the local file `build/voice-comparison/gta-leonida-38.wav`.

### Five paired voice samples from build 38

We generated each line again with female Russian VoxCPM2 and female Russian VoiceDesign from the build 38 app bundle. Both received identical text without context, with Game mode pause handling and foreground volume. We played the audio offline through AVAudioEngine at the profile speeds of 1.15× and 1.25× respectively. Integrated loudness was measured per line after trimming edge silence.

| Pair starts at | Line | VoxCPM2, LUFS | VoiceDesign, LUFS |
| --- | --- | ---: | ---: |
| 0.00 s | Думаешь, мне обидно? Думаешь, я какая-то снежинка? | −29.62 | −18.86 |
| 7.23 s | У меня кожа такая прочная, что вакцины ничего сделать не могут. | −30.46 | −13.61 |
| 14.17 s | Зайка, я всю жизнь запекаюсь под солнцем Леониды. | −23.46 | −20.58 |
| 21.63 s | Тише. Он за дверью. | −32.97 | −16.57 |
| 26.08 s | Остынь! Смешно ведь было, правда? | −25.20 | −22.19 |

Both files last 31.4 s and play VoxCPM2 first in each pair. The first retains the profile levels. In the second we adjusted each line with constant gain to −24 LUFS within 0.4 LU and checked headroom. The local files are `build/voice-comparison/gta-voices-38-profile.wav` and `build/voice-comparison/gta-voices-38-matched.wav`.

## Audio cache in Lucia’s conversation with the tourists

In the 30-second recording, we tested “Завязывай тусоваться с этим челом…”. The subtitle first appears in frame 375 at 18.75 s. A request to warmed-up Russian VoiceDesign 1.7B returned its first PCM in 97.2 ms. After restart, retrieving the same voice’s cached audio from disk took 3.7 ms. On replay, the line spent an additional 183 ms in the queue and reached the player 99 ms later.

| Run | Display → queue, ms | Queue → request, ms | Request → PCM, ms | PCM → player, ms | Display → player, s | Confirmed / spoken | From cache / newly synthesized |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty cache | 359.4 | 2009.7 | 97.2 | 0.6 | 2.467 | 16 / 13 | 0 / 13 |
| After restart | 365.8 | 2192.6 | 3.7 | 3.4 | 2.566 | 15 / 12 | 11 / 1 |

All five of Lucia’s lines reached the player in both runs. The queue skipped “Ты на моей земле…” and “Не, что мне твоя болтовня…” both times. The first run also skipped “Нам, э-Э…”, and the second skipped “Отцепись ты от нас!”. On replay, “Нам, э-Э…” received audio for the first time and the other eleven lines played from cache. Playback finished and the queue drained after both runs.

The harness displayed 600 frames on a Mac at 20 frames/s and captured its own AppKit window through ScreenCaptureKit. A copy of the GTA profile retained both regions, L2, PS Remote Play at 8 Hz, character priority and 1.25× speed. The output mixer was muted. The model processes, player, catalogue and queue were active. We restarted the app with the same temporary library directory. Display times came from actual frame presentation. Voice process calls and file reads identified the source of the audio. This measures one recorded scene in a local window. PlayStation network latency is outside the measurement.

The cache test covers all seven voice types, Russian VoiceDesign intonation, pause handling, file integrity, reuse of preparation already in progress, and priority for a live line. One test forces a separate process to exit during a write. The next open cleans up only the abandoned temporary file and preserves another producer’s active write. With the player full, the test engine delivers 2 MiB of PCM. The test checks every byte after buffers become available, including when the cache directory is inaccessible. With `--real-voice`, the test also starts the installed Silero voice with a muted AVAudioEngine, unloads the process and reads the saved audio at a different speed and background volume. The first buffer arrived in 3436 ms from a cold start and in 7 ms from cache. [Cache test](../Tests/DialogueAudioTests.swift)
