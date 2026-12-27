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

## XTTS-v2, Russian F5-TTS and ESpeech

December 27, 2026. The same four lines, warm-up and eight measured requests ran in a standalone PyTorch environment. The app and installer stayed unchanged. All three models cloned the Russian Qwen reference (`Voice/qwen-reference.wav`). The Apple GPU ran every row except the CPU one. Runs were sequential, although a model download was still active during the XTTS-v2 runs. RSS excludes GPU allocations.

| Model | Median ms | Max ms | Speed | Peak RSS GiB |
| --- | ---: | ---: | ---: | ---: |
| XTTS-v2, GPU | 184 | 282 | 4.28× | 1.54 |
| XTTS-v2, CPU | 493 | 563 | 1.31× | 3.78 |
| F5-TTS Russian v4, normal tempo | 5253 | 6562 | 1.12× | 1.35 |
| F5-TTS Russian v4, 1.4× tempo | 4932 | 5595 | 0.89× | 1.34 |
| ESpeech RL-V2, normal tempo | 5882 | 6348 | 1.08× | 1.35 |
| ESpeech RL-V2, 1.4× tempo | 4544 | 5852 | 0.88× | 1.35 |

XTTS-v2 streamed its audio. F5-TTS and ESpeech returned complete utterances, used 32 steps in half precision and received automatic stress marks from the RUAccent copy in the TeraTTSv2 pack. In full precision F5-TTS took 24,655 ms at the median. The 1.4× tempo compensates for the slow reference.

Local Parakeet v3 checked all eight clips of each run. XTTS-v2 added a stray syllable after “Леониды” in one of two passes on both the GPU and the CPU, and “снежинка” was recognized as “снеженка” in all four clips. F5-TTS kept every word at normal tempo and dropped “Думаешь, мне обидно?” once at 1.4×. ESpeech dropped the opening word once at each tempo. Recognition can also be wrong, so listen before attributing an error to synthesis. Naturalness was not rated.

The listening page with the eight earlier voices is local only at `samples/gta-voice-test/Listen-dec27/index.html`. It plays the first pass, with F5-TTS and ESpeech at 1.4×. The scripts are in `samples/tts-candidates/tools/`. The standalone model copies were deleted after the comparison, and the revisions below identify them.

- [coqui/XTTS-v2](https://huggingface.co/coqui/XTTS-v2/tree/6c2b0d75eae4b7047358e3b6bd9325f857d43f77) · Coqui Public Model License, non-commercial
- [Misha24-10/F5-TTS_RUSSIAN](https://huggingface.co/Misha24-10/F5-TTS_RUSSIAN/tree/ea166adeae4c80ec5ee423a671e2bdb83906cf84) · CC BY-NC 4.0
- [ESpeech/ESpeech-TTS-1_RL-V2](https://huggingface.co/ESpeech/ESpeech-TTS-1_RL-V2/tree/f582b6e5897fe8a5835059405a8439d13bdf7684) · Apache 2.0

## App integration in build 134

Bundled preview clips · XTTS-v2 [female](../../Voice/VoiceSamples/xtts_female_ru.wav), [male](../../Voice/VoiceSamples/xtts_male_ru.wav) · F5-TTS Russian [female](../../Voice/VoiceSamples/f5_female_ru.wav), [male](../../Voice/VoiceSamples/f5_male_ru.wav) · ESpeech [female](../../Voice/VoiceSamples/espeech_female_ru.wav), [male](../../Voice/VoiceSamples/espeech_male_ru.wav)

December 27, 2026. [cloning_worker.py](../../Voice/cloning_worker.py) runs all three engines and [cloning.files](../../Voice/cloning.files) pins every model file by revision, size and SHA-256. The voices follow the 5.3-second Russian Fish Audio references instead of the Qwen clip. A shorter reference more than halves the F5-TTS and ESpeech generation time.

The installed workers read eight texts with each voice, from “Да.” to a 290-character paragraph. The machine was an M5 Pro with 48 GiB. Later passages of a paragraph are generated while the first one plays. Peak memory is the physical footprint of the worker, including GPU buffers.

| Pack | Model load s | First PCM ms | Total for 4–6 s of speech | 290 characters | Peak memory |
| --- | ---: | ---: | ---: | ---: | ---: |
| XTTS-v2 | 10.2 | 192–226 | 0.8–1.3 s | 5.0–6.4 s for 18–20 s of speech | 4.9 GB |
| F5-TTS Russian | 6.6 | 1,547–2,738 | 2.2–3.0 s | 11.7 s for 24 s of speech | 5.7 GB |
| ESpeech | 6.7 | 1,664–2,884 | 2.2–2.9 s | 12.6–13.1 s for 24 s of speech | 5.7 GB |

Generation time depends on the load. In a later run with memory sampling, the F5-TTS and ESpeech paragraphs took 18–20 s and their first PCM took 4.1–4.7 s, which is still faster than playback.

- **Closing period in XTTS-v2.** The model read a stray syllable after a closing period in 5 of 12 clips. Without the period it did so in 0 of 12, so the worker removes it.
- **Loudness.** XTTS-v2 and the female ESpeech voice were 4–6 LU louder than the TeraTTSv2 previews. The worker lowers them to about −23 LUFS. It also trims up to 0.7 s of silence before F5-TTS and ESpeech speech and keeps F5-TTS below clipping.
- **Load time.** The first start took 32–40 s without compiled Python files. The installer now compiles them. XTTS-v2 also skips random initialization of weights that the checkpoint replaces, with byte-identical audio. The app waits up to 60 seconds for these models to load.
- **Words.** Parakeet v3 recognized every word of the paragraph for all six voices. “Вайс-Сити” was misheard in five of six clips. For XTTS-v2 it also wrote “снеженка” or “сниженка” for “снежинка” and got “Леониды” wrong with both voices. It heard “цвет” for “свет” in the female F5-TTS preview. These lines need a listening check.
- **Existing recordings.** The installer script is part of each recording's identity. The app maps the new script to the previous one, and [a test](../../Tests/DialogueAudioTests.swift) fails if a later edit would orphan saved recordings.

A probe build with the packaged resources installed each pack through the pack window in a temporary home folder, F5-TTS and ESpeech in Russian and XTTS-v2 in English. It showed each stage, played both voices live and from saved recordings at zero volume, and removed ESpeech and XTTS-v2. The first line after installation started after 12–15 s, including the model load. An F5-TTS file cut off at 20 of 54 MB continued from that point.

XTTS-v2 was installed completely over the network. The large F5-TTS and ESpeech files came from checksummed local copies of the same downloads. Homebrew was hidden during all three installations.
