# Changelog

<!-- Add a section for each release, with the newest version first. -->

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
