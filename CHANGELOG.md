# Changelog

<!-- Add a section for each release, with the newest version first. -->

## [1.2.0](https://github.com/watscho/subtitle-reader/releases/tag/v1.2.0) · 2026-12-01

- Expanded **VoiceDesign 1.7B** to four voices. Choose a female or male voice in either Russian or English.
- Added **VoxCPM2** and **Fish Audio S2 Pro** as downloadable offline packs. Each adds two Russian and two English voices.
- Improved Qwen and VoiceDesign delivery, including shorter pauses in Game mode, Russian pronunciation fixes, and delivery cues from nearby dialogue for Russian VoiceDesign.
- Added separate playback speed settings for Qwen and VoiceDesign in Game mode, VoxCPM2, and Fish S2 Pro. The defaults are 1.25×, 1.15× relative to the tuned VoxCPM2 tempo, and 1.00×, respectively.
- Standardized voice menu labels across packs with the model, voice type, and language.
- Added a download percentage and progress bar for model files. The app reconnects to an active installation after being reopened.

### Voice latency

Warm synthesis on an Apple M5 Pro with 48 GB of memory and macOS 27.2.1. Each of the 23 built-in voices ran the same three phrases for its language ten times, for 690 timed requests. Workers were warmed up first. Times run from sending text to receiving the first PCM audio, with standard delivery settings and no preceding dialogue. Screen capture, OCR, queue wait, and playback are outside the measurement.

P90 is the 27th fastest of 30 measurements. The last column shows published 1.1.0 medians where the voice existed in that release. A dash means the voice is new in 1.2.0.

| Language | Voice | 1.2.0 median (ms) | 1.2.0 P90 (ms) | 1.1.0 median (ms) |
| --- | --- | ---: | ---: | ---: |
| Russian | VoiceDesign 1.7B · Женский | 87 | 151 | 89 |
| Russian | VoiceDesign 1.7B · Мужской | 85 | 152 | — |
| Russian | VoxCPM2 · Женский | 644 | 1205 | — |
| Russian | VoxCPM2 · Мужской | 525 | 1122 | — |
| Russian | Fish S2 Pro · Женский | 682 | 784 | — |
| Russian | Fish S2 Pro · Мужской | 692 | 764 | — |
| Russian | Silero · Женский 1 | 20 | 22 | 21 |
| Russian | Silero · Женский 2 | 20 | 21 | 21 |
| Russian | Silero · Мужской 1 | 19 | 21 | 20 |
| Russian | Silero · Мужской 2 | 19 | 19 | 19 |
| Russian | Qwen · Женский | 147 | 163 | 145 |
| English | VoiceDesign 1.7B · Female | 83 | 86 | — |
| English | VoiceDesign 1.7B · Male | 84 | 85 | — |
| English | VoxCPM2 · Female | 829 | 1830 | — |
| English | VoxCPM2 · Male | 1087 | 1938 | — |
| English | Fish S2 Pro · Female | 681 | 820 | — |
| English | Fish S2 Pro · Male | 693 | 770 | — |
| English | Silero · Female 1 | 25 | 43 | 26 |
| English | Silero · Male 1 | 27 | 54 | 28 |
| English | Silero · Female 2 | 25 | 36 | 25 |
| English | Silero · Male 2 | 27 | 49 | 28 |
| English | Kokoro · Female 1 | 227 | 240 | 223 |
| English | Kokoro · Female 2 | 255 | 270 | 242 |

The benchmark uses the [same phrases as 1.1.0](#voice-latency-1). The CSV records each attempt and includes time to the last worker response. Imported Piper voices depend on the model you select. [Download the raw measurements](https://github.com/watscho/subtitle-reader/releases/download/v1.2.0/voice-latency.csv).

## [1.1.0](https://github.com/watscho/subtitle-reader/releases/tag/v1.1.0) · 2026-12-01

- Added capture for individual app windows. Select the subtitle area on a live preview. Reading can continue while another window covers the source.
- Fixed the conversion from window coordinates to capture pixels on Retina displays.
- Added calm, tense, and sharp delivery to the Russian Qwen voice. Subtitle Reader selects the delivery from cues in the subtitle text.
- Added **VoiceDesign 1.7B (RU)** as an optional offline voice that follows a delivery instruction for each subtitle.

### Voice latency

Warm synthesis on an Apple M5 Pro with 48 GB of memory and macOS 27.2.1. Each voice ran the same three phrases for its language ten times each. The numbers measure time from sending text to the voice worker until receiving its first PCM audio. Screen capture, OCR, queue wait, and audio playback are outside this measurement.

| Language | Voice | Pack | Median (ms) | P90 (ms) |
| --- | --- | --- | ---: | ---: |
| Russian | Kseniya | Silero | 21 | 22 |
| Russian | Xenia | Silero | 21 | 22 |
| Russian | Aidar | Silero | 20 | 22 |
| Russian | Eugene | Silero | 19 | 20 |
| Russian | Qwen (RU) | Qwen | 145 | 153 |
| Russian | VoiceDesign 1.7B (RU) | VoiceDesign | 89 | 98 |
| English | Alex | Silero | 26 | 45 |
| English | Jamie | Silero | 28 | 57 |
| English | Emma | Silero | 25 | 37 |
| English | Ryan | Silero | 28 | 51 |
| English | Heart | Kokoro | 223 | 233 |
| English | Bella | Kokoro | 242 | 267 |

| Phrase | Russian | English |
| --- | --- | --- |
| 1 | Я подожду тебя у машины. | I'll wait for you by the car. |
| 2 | Тише… Нас заметили. | Quiet… They've spotted us. |
| 3 | Беги! Они уже близко. | Run! They're already close. |

The results cover the voices available in Subtitle Reader's downloadable packs. Imported Piper voices depend on the model you select. [Download the raw measurements](https://github.com/watscho/subtitle-reader/releases/download/v1.1.0/voice-latency.csv).

## [1.0.2](https://github.com/watscho/subtitle-reader/releases/tag/v1.0.2) · 2026-11-30

- Added **Game** and **Movie** modes. You can switch while reading, and the app remembers your choice.
- **Game** finishes the current line and trims the oldest unread dialogue when it falls three seconds behind. Longer backlogs lose more lines. After two seconds without visible dialogue, the mode keeps the last waiting line. Highlighted objectives and manual repeats stay queued.
- **Movie** reads every recognized line in order, including after the scene ends.
- Automatic speed responds faster in both modes. With a backlog, playback can reach 50% above the selected rate, up to 2×, and the main window shows the current speed during the boost.
- Highlighted objectives are queued separately from dialogue. Two rows of dialogue can still be read together as a single subtitle.
- Documented how to improve recognition when PS Remote Play looks blurry or heavily compressed. See [Subtitles in PS Remote Play](README.md#subtitles-in-ps-remote-play).

## [1.0.1](https://github.com/watscho/subtitle-reader/releases/tag/v1.0.1) · 2026-11-29

- Highlighted game objectives are read once while active, including when they briefly disappear or dialogue changes above them.
- Subtitle rows are confirmed independently across fresh frames. Small OCR changes and clipped words are less likely to cause repeated readings.
- Improved recognition of low-contrast text in compressed streams.
- Added more confirmation before switching between English and Russian, reducing unintended language switches.
- Made mirrored-text detection more stable when recognition quality drops for a frame.
- Documented how to update the app while keeping saved settings, capture regions, and voice packs.

## [1.0.0](https://github.com/watscho/subtitle-reader/releases/tag/v1.0.0) · 2026-11-28

- First public release for Apple Silicon Macs running macOS 15 or later. Reads on-screen English and Russian subtitles aloud using local recognition and speech synthesis.
- Added automatic language detection, separate English and Russian voice selection, and a bilingual interface.
- Added a 2.4 MB installer and in-app downloads for Silero, Kokoro, and Qwen voice packs. Voice packs work offline after setup.
- Added importing of Piper voices from an ONNX model and its matching JSON file.
- Added a two-line preview, saved capture regions, mirrored-text correction, and filters for signs and license plates.
- Added voice samples, speed and volume controls, adaptive playback, and a shortcut to replay the last completed subtitle.
- Published the source under the MIT License and included third-party licensing notices.
