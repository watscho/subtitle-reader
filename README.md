<p align="center"><img src="Assets/AppIcon.png" width="104" alt="Subtitle Reader icon"></p>

<h1 align="center">Subtitle Reader</h1>

<p align="center"><strong>Hear subtitles while you play games or watch movies.</strong><br>
Offline English and Russian subtitle reading for macOS.</p>

<p align="center"><a href="https://github.com/watscho/subtitle-reader/releases/latest">Download for Mac</a> · <a href="CHANGELOG.md">Changelog</a></p>

## Inspired by the launch of GTA VI

Subtitle Reader started when **Grand Theft Auto VI** came out. During a chase or a fast cutscene, reading subtitles means looking away from the action. Subtitle Reader reads the dialogue already on your screen so you can keep watching the game.

Use it with **GTA VI through PS Remote Play** or another game visible on your Mac. Subtitle Reader detects whether each line is in English or Russian and uses the voice you chose for that language. Recognition and speech synthesis run locally.

### Subtitles in PS Remote Play

PS Remote Play video can look blurry or heavily compressed, especially when the connection is unstable. Small letters may be misread or missed entirely. **If the game has a subtitle size setting, choose a larger size.** Then check the preview in Subtitle Reader and redraw the capture region if the larger text extends outside it.

## Watch movies without a Russian dub

If a movie or series has Russian subtitles and plays with its original audio, turn on the Russian subtitles in your player and select the subtitle area in Subtitle Reader. The app reads each line aloud in your chosen Russian voice over the original audio. Use the preview to check that macOS can capture the subtitles in your player.

## Get started

**Requirements:** Apple Silicon Mac, macOS 15 or later, and screen recording permission.

1. Open the `.dmg` from [Releases](https://github.com/watscho/subtitle-reader/releases/latest) and drag **Subtitle Reader** into **Applications**.
2. Enable subtitles in your game or video player and keep them visible on your Mac.
3. Install a pack under **Offline voice packs**. **Download Silero** gives you voices for both languages. Choose a voice for each language and click a speaker button to hear a sample. Click **EN** or **RU** in the upper-right corner to change the interface language.
4. Click **Window…** and choose the game, player, or browser window. When a subtitle appears in the live window preview, draw a box around it. Check the recognized text, then press **Enter** or click **Start reading**. Use **Screen region** to draw directly on a display.

Window capture continues when another window covers the selected one. Keep the video playing and the source window unminimized. To use other browser tabs while watching, keep the video in a separate browser window. Switching tabs in the captured window changes its contents.

The preview and live reading automatically correct horizontally mirrored text in camera windows. **Start** reuses the selected window while Subtitle Reader is open. Screen regions are saved across relaunches. Draw a new region if the video layout changes. This build is ad hoc signed. macOS may ask you to approve the first launch in **System Settings → Privacy & Security**.

To update, quit Subtitle Reader and replace it in **Applications** using the new DMG. Your saved region, settings, and installed voice packs carry over.

## Download voices

Download a voice pack from inside Subtitle Reader. Each pack needs internet access for setup and reads subtitles offline once installed.

| In-app download | Voices |
| --- | --- |
| **Silero** | 4 Russian and 4 English voices. Setup also installs PyTorch. |
| **Kokoro** | 2 English voices. |
| **Qwen** | 1 Russian voice with calm dialogue, tense warnings, and sharp urgent commands. The download is about 2 GB. |
| **VoiceDesign 1.7B** | 1 Russian voice that follows a delivery instruction for each subtitle. The model download is about 2.3 GB. |

See [voice latency measurements](CHANGELOG.md#voice-latency) for all 12 voices.

To free up space, hover over an installed pack and click **×**. To import your own **Piper** voice, click **+** next to the matching Russian or English speaker button and select the `.onnx` file. Keep its matching `.onnx.json` file in the same folder. The first import downloads the Piper runtime.

## While playing or watching

| Feature | What it does |
| --- | --- |
| **Eight offline Silero voices** | Russian Kseniya, Xenia, Aidar, and Eugene, plus English Alex, Jamie, Emma, and Ryan. |
| **Automatic language selection** | Each subtitle and replay uses the chosen voice for its detected language. |
| **Two-line preview** | Shows both rows before reading. The OCR filter helps ignore signs and license plates. |
| **Game mode** | If dialogue falls three seconds behind, the reader finishes the current line and keeps a recent stretch of dialogue. It drops more older lines from longer queues. After two seconds without visible dialogue, it keeps the last waiting line. Highlighted objectives and manual repeats stay in the queue. |
| **Movie mode** | Reads all recognized lines in order, including after a scene ends. |
| **Automatic speed** | Both modes speed up when lines overlap, by up to 50% above your selected speed, with a limit of 2×. The window shows the faster rate while it is in use. Playback eases back to your selected speed as the queue clears. |
| **Instant repeat** | Press **Control + Shift + R** to replay the last completed subtitle. |

Choose **Game** or **Movie** in the main window, even while reading. The app starts in **Movie** mode and remembers your choice.

## Build from source

Install the Xcode Command Line Tools and build the app:

```sh
./build.sh
```

The development app is built at `build/Subtitle Reader.app`. Run `./package.sh` to make the disk image.

Downloaded voice packs live in `~/Library/Application Support/Subtitle Reader/Voice Models/` and are available to both the installed app and the development build. For automated setup, run `./setup-voices.sh` with `silero`, `kokoro`, `qwen`, or `qwen-design` to use the same installer as the app.

## License

The Subtitle Reader application code and project documentation are available under the [MIT License](LICENSE). Copyright © 2026 Vacho Aivazov.

## Third-party credits

The Silero voice pack downloads the original Russian and English [Silero Models](https://github.com/snakers4/silero-models) under **CC BY-NC-SA 4.0** for noncommercial use. It also installs Python Build Standalone, PyTorch, and their dependencies. See the [third-party notices](Licenses/README.md) for license details.

Subtitle Reader is an independent project inspired by the launch of [Grand Theft Auto VI](https://www.rockstargames.com/VI), a Rockstar Games title.
