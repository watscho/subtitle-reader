<p align="center"><img src="Assets/AppIcon.png" width="104" alt="Subtitle Reader icon"></p>

<h1 align="center">Subtitle Reader</h1>

<p align="center"><strong>Hear Russian subtitles while you play GTA VI.</strong><br>
A macOS app that reads the subtitles already on your game screen.</p>

<p align="center"><a href="https://github.com/watscho/subtitle-reader/releases/latest">Download for Mac</a> · <a href="README.ru.md">Русская версия</a></p>

![Two Russian subtitle lines over a rainy scene from the demo](Assets/game-subtitle-demo.jpg)

*Original test footage with two-line Russian subtitles. [Watch the 16-second demo](test-frames/game-subtitle-test.mp4).*

## Keep your eyes on the game

In a GTA VI chase or a fast cutscene, reading Russian subtitles means looking down just when something happens on screen. Subtitle Reader watches a small region of your Mac display and reads the Russian dialogue aloud. Use it with GTA VI in PS Remote Play or with another game visible on your Mac.

The app recognizes subtitles already displayed in Russian. Your game needs Russian subtitles enabled, and the picture has to be visible on your Mac.

## Install and play

**Requirements:** Apple Silicon Mac, macOS 15 or later, and macOS screen recording permission.

1. Download the `.dmg` from [Releases](https://github.com/watscho/subtitle-reader/releases/latest), open it, and drag **Subtitle Reader** into **Applications**.
2. Open your game or PS Remote Play and enable Russian subtitles.
3. Open Subtitle Reader and click **«Выбрать область»** (Select region). Draw a box around the subtitles.
4. Check the live preview, then press **Enter** or click **«Озвучивать»** (Start reading).

The app remembers the selected region. Use **«Старт»** (Start) next time, or **«Сменить область»** (Change region) if the game window moved. The current interface is in Russian.

This local build uses an ad hoc signature. If macOS asks for launch approval, use **System Settings → Privacy & Security**.

## During play

- **Two-line subtitles.** Both rows appear in the preview and are read as one utterance. The text filter helps ignore signs and license plates.
- **A voice that catches up.** Utterances stay in order. Playback speeds up gradually as seconds of speech accumulate, then returns to your selected rate.
- **Repeat without leaving the game.** Press **Control + Shift + R** to replay the last completed utterance.
- **Local voices.** The installer includes Silero's Kseniya and Xenia voices. You can also choose macOS Milena and adjust volume and speed. Screen frames and speech processing stay on your Mac.

## Build from source

Run `./build.sh` on a Mac with the Xcode command-line tools. It creates `build/Subtitle Reader.app` and uses the system voice by default when no Silero runtime is present. To package the optional voices, `package.sh` takes a standalone Python distribution that matches the Python version in the project's local `.silero/venv` and uses the local `.silero/v5_6_ru.pt` model.

Subtitle Reader is an independent project. Grand Theft Auto VI is a Rockstar Games title. The original speech model is credited to the [Silero Team](https://github.com/snakers4/silero-models) and distributed under [CC BY-NC-SA 4.0](https://github.com/snakers4/silero-models/blob/master/LICENSE).
