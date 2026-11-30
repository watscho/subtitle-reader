# Changelog

<!-- Add a section for each release, with the newest version first. -->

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
