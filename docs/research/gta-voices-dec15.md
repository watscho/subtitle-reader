# Russian GTA dialogue on Apple M5 Pro, 48 GiB

December 15, 2026. This standalone test used the five Russian packs from build 124 and three external ONNX CPU models. The app and installer stayed unchanged. The test recordings are local only. Listen locally in `samples/gta-voice-test/Listen/index.html` or use the WAV files next to it. The comparison files play each line in table order.

Each worker read “Ну, привет!” before two passes over four lines. Median and maximum latency run from text submission to the first PCM chunk. Speed divides total audio duration by total synthesis wall time. Peak RSS samples the process every 40 ms during synthesis and excludes separate services and GPU allocations outside RSS. Capture, OCR, playback, loading and reference encoding are excluded. Pack workers include process communication and PCM conversion. The ONNX tests call the models directly. Downloads ran during some measurements. Treat the results as a small exploratory comparison.

| Voice | Median ms | Max ms | Speed | Peak RSS GiB |
| --- | ---: | ---: | ---: | ---: |
| Silero Kseniya | 33 | 35 | 107.54× | 0.95 |
| Supertonic 3 F1 | 797 | 896 | 5.58× | 0.53 |
| Qwen VoiceDesign | 94 | 98 | 3.23× | 2.37 |
| TeraTTSv2 ru_f1 | 142 | 160 | 19.14× | 2.70 |
| VoxCPM2 | 1156 | 1709 | 2.27× | 2.43 |
| MOSS-TTS-Nano | 174 | 201 | 1.91× | 2.97 |
| Qwen Base | 246 | 269 | 2.72× | 2.10 |
| Fish S2 Pro | 764 | 1843 | 0.75× | 4.99 |

The [tourist dialogue and short interjection](../npc-dialogue-audio.md) used the following text.

1. Думаешь, мне обидно? Думаешь, я какая-то снежинка?
2. Зайка, я всю жизнь запекаюсь под солнцем Леониды.
3. У меня кожа такая прочная, что вакцины ничего сделать не могут.
4. Расслабься!

We selected female voices with no player acceleration, requested compact pauses from the app workers and used four ONNX inference threads for the new engines. Supertonic used eight steps and returned complete utterances. Default threading took 1,430 ms at the median. Tera used the distilled model with automatic stress marking. MOSS decoded one frame at a time with the bundled Russian Qwen reference.

The listening set uses the first pass, trimmed at the edges and normalized per clip to −23 LUFS at 24 kHz mono. All 32 files decoded and measured within 0.1 LU of target. Local Whisper Base missed the second question for MOSS and struggled with the vaccine phrase for VoiceDesign. Listen to both before attributing these differences to synthesis. Naturalness, live queue performance and sustained memory use remain untested.

## Model revisions

- [OpenMOSS-Team/MOSS-Audio-Tokenizer-Nano-ONNX](https://huggingface.co/OpenMOSS-Team/MOSS-Audio-Tokenizer-Nano-ONNX/tree/ceff0d0749bfb3fa2d61149794ec6feef0d1e1ae)
- [OpenMOSS-Team/MOSS-TTS-Nano-100M-ONNX](https://huggingface.co/OpenMOSS-Team/MOSS-TTS-Nano-100M-ONNX/tree/1a901c370ea95b087bb36ed0b6e227c51c9801ef)
- [TeraSpace/TeraTTSv2](https://huggingface.co/TeraSpace/TeraTTSv2/tree/4c3bf2eb99c148cb657af10bd3bf717befb714c8)
- [Supertone/supertonic-3](https://huggingface.co/Supertone/supertonic-3/tree/3cadd1ee6394adea1bd021217a0e650ede09a323)

## TeraTTSv2 Russian voices

The same four lines were synthesized with each Russian preset in one shared model session. The standalone player is at `samples/gta-voice-test/Tera/index.html`. The two female presets are `ru_f1` and `ru_f2`. The two male presets are `ru_m1` and `ru_m5`. All 16 first-pass clips measured −23 LUFS within 0.1 LU. The combined ru_f1 WAV matched the earlier tera.wav byte for byte. All four voice files had distinct hashes. ZIP integrity and the player controls passed local checks using simulated audio events.

## App integration in build 125

Bundled preview clips · [f1](../../Voice/VoiceSamples/tera_ru_f1.wav) · [f2](../../Voice/VoiceSamples/tera_ru_f2.wav) · [m1](../../Voice/VoiceSamples/tera_ru_m1.wav) · [m5](../../Voice/VoiceSamples/tera_ru_m5.wav)

The installer reused the local comparison files in its staging folder and installed a dedicated Python environment. The packaged manifest matched all 50 installed files by size and SHA-256 (915,029,275 bytes excluding the environment). The setup verified synthesis before publishing the pack. A complete repeat download over the network was not tested.

The packaged worker returned distinct 44.1 kHz PCM for each voice on “Думаешь, мне обидно? Думаешь, я какая-то снежинка?” and “У нас 42 билета на поезд.” All four voices completed a muted playback through SubtitleVoice on “Подожди. Ты видишь?” A second pass after unloading the worker completed from cache. The bilingual picker tests used temporary profiles and fixture files, checked the four previews, verified installed ordering ahead of Silero and selected ru_f1. The automatic gender tests covered ru_f1 and ru_m1. Live console latency remains unmeasured.

## TeraTTSv2 game worker retention

December 15–16, 2026. A diagnostic Reader used the saved GTA VI New window selection, a temporary profile copy, an empty recording cache and only the installed TeraTTSv2 pack. Playback ran at zero volume. All four live lines used ru_m1. The clock measured audio scheduling and playback completion callbacks, not acoustic output. The release build had previously logged 11 synthesis requests with the worker unready during a memory warning. Their median time to first PCM was 4,589 ms (4,030–5,779 ms). These were different lines and memory conditions.

The updated Reader opened PS Remote Play in 0.31 s under normal pressure. The worker became ready at 4.60 s, before the first subtitle. All intervals below are milliseconds. Capture includes recognition through enqueue. The gap includes any time waiting for the game to display another subtitle.

| Line | Capture | Queue | First PCM after request | Scheduling | Total to scheduled audio | Gap since previous completion |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 121 | 3 | 156 | 44 | 324 | — |
| 2 | 121 | 5 | 123 | 7 | 256 | 845 |
| 3 | 120 | 419 | 108 | 9 | 656 | 125 |
| 4 | 117 | 5 | 147 | 5 | 274 | 19,183 |

Only line 3 was already queued at the previous completion. The first PCM median was 135 ms. The long quiet interval before line 4 did not require a reload.

For a separate check, the test called the Reader's warning handler without changing system memory pressure. Five scripted lines entered the playback queue after a 3.53 s warm-up. All used live synthesis with the worker ready. First PCM took 135, 134, 144, 169 and 141 ms. The four queued transitions took 142, 148, 185 and 151 ms from completion to scheduling. Sampling every 50 ms showed the last generation completing at 12.65 s and the worker gone at 42.64 s. The idle clock starts at synthesis completion, so playback can overlap the idle interval.
