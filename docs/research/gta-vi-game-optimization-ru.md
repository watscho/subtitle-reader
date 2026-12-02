# Speech playback tests on GTA recordings

Four user recordings from December 1 supplied the test scenes. The baseline runs fed frames to Apple Vision and the reader’s subtitle filter at 5 Hz. Seven runs with different capture regions processed 2,900 frames in total, including replays of the same scenes.

| Recording and offset | Original behavior | Acceptance criterion |
| --- | --- | --- |
| 21:06:25, 00:14 | “Мы идем к успеху…” entered the queue four times under two spellings of the speaker’s name. | One event for Dre'Quan. |
| 21:14:27, 00:28–00:38 | The bottom line about investments repeated. When the objective appeared, the start of the next line disappeared. | Both lines reach the queue in full, once each. “Следуйте за Рокси” is a separate objective. |
| 21:15:52, 00:45–00:52 | The reader spoke “Ну, извините!” three times as the objective highlight flickered. | One Bae-Luxe line and one separate objective. |
| 21:15:52, 01:13–01:18 | Two spellings of the speaker’s name caused the parking instruction to repeat. | One instruction from one character. |
| 21:22:56, 00:20–00:21 | “Ладно” appeared at the end of the partygoer’s line while it was still on screen. | Read only the newly added words. |
| 21:22:56, 00:38–00:44 | Jackie’s line about her sweetheart lost its first row and speaker name. | All three rows reach the queue as a single Jackie line with either capture region. |
| 21:22:56, 00:46 and 01:11 | Two separate lines from a local resident ended with “Покажи, покажи”. | Both reach the queue. |
| 21:22:56, 01:35–01:40 | With the narrow region, Kamal’s full line ending in “Я завязал” entered the queue twice. | One full line from Kamal and a separate reply from Jackie. |

A separate screenshot showed the speaker “Брат Гуардиа” and the language tag “[По-испански]”. We tested game and movie modes with four capture regions and four downscaled copies. In game mode, the reader sent “Эй, похоже, в наши ряды затесалась крыса” to the synthesizer. A local transcription of the resulting VoiceDesign audio returned the same words.

## Speech timing

We warmed up the Russian VoiceDesign 1.7B voices, set speed to 1.25×, and set volume to zero. Recognition events entered the game queue at their recorded times. The app synthesized speech and scheduled the first buffer. The table measures seconds from subtitle confirmation to scheduling that buffer for playback. The measurement ends before the output device produces sound.

| Comparison | Line | Baseline (s) | After change (s) |
| --- | --- | ---: | ---: |
| Previous and updated recognition, priority off | Bae-Luxe, first “Ну, извините!” | 4.29 | 1.34 |
| Updated recognition, priority off and on | Local woman, “Джеки — это кто?” | 4.21 | 4.21 |
| Same comparison | Bae-Luxe, “Что тебе сказали?” | 4.40 | 1.14 |
| Same comparison | Lucia, “Она в спальне…” | 3.83 | 0.55 |

The first comparison used a 13-second scene with an objective at Peewees. The second replayed 00:29–01:05.6, starting with an empty queue. With priority on, the queue skipped the waiting line “Мы познакомились в инете. Это её машина”. With priority off, the reader spoke it. For “Она в спальне…”, queue wait times were 3.71 s with priority off and 0.43 s with it on. The model returned the first PCM audio in 0.11 s in both runs. These measurements cover individual lines. During live play, latency depends on the capture region, model, Mac workload, and preceding lines.

The GTA VI profile enables dialogue priority by default. To turn it off, open **Game → Characters → Prioritize character dialogue**. The reader remembers this choice after restart. An approved character assigned to Background receives normal priority. For the next live check, the reader logs each stage’s duration under the `SpeechTiming` system log category.
