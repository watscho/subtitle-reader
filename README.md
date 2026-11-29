<p align="center"><img src="Assets/AppIcon.png" width="104" alt="Subtitle Reader icon"></p>

<h1 align="center">Subtitle Reader</h1>

<p align="center"><strong>Hear subtitles while you play games or watch movies.</strong><br>
Offline English and Russian subtitle reading for macOS.</p>

<p align="center"><a href="https://github.com/watscho/subtitle-reader/releases/latest">Download for Mac</a></p>

## What's new in 1.0.1

- Highlighted game objectives are read once while active, even if they briefly disappear or dialogue changes above them.
- Low-contrast subtitles are easier to pick up in compressed streams, and small recognition errors are less likely to repeat a line.
- A switch between English and Russian requires additional matching frames, reducing false language switches.

## Inspired by the launch of GTA VI

Subtitle Reader started when **Grand Theft Auto VI** came out. During a chase or a fast cutscene, reading subtitles means looking away from the action. Subtitle Reader reads the dialogue already on your screen so you can keep watching the game.

Use it with **GTA VI through PS Remote Play** or another game visible on your Mac. Subtitle Reader detects whether each line is in English or Russian and uses the voice you chose for that language. Recognition and speech synthesis run locally.

## Watch movies without a Russian dub

If a movie or series has Russian subtitles and plays with its original audio, turn on the Russian subtitles in your player and select the subtitle area in Subtitle Reader. The app reads each line aloud in your chosen Russian voice over the original audio. Use the preview to check that macOS can capture the subtitles in your player.

## Get started

**Requirements:** Apple Silicon Mac, macOS 15 or later, and screen recording permission.

1. Open the `.dmg` from [Releases](https://github.com/watscho/subtitle-reader/releases/latest) and drag **Subtitle Reader** into **Applications**.
2. Enable subtitles in your game or video player and keep them visible on your Mac.
3. Install a pack under **Offline voice packs**. **Download Silero** gives you voices for both languages. Choose a voice for each language and click a speaker button to hear a sample. Click **EN** or **RU** in the upper-right corner to change the interface language.
4. Click **Select region**, draw a box around the subtitles, and check the preview. Press **Enter** or click **Start reading**.

The preview and live reading automatically correct horizontally mirrored text in camera windows. The app remembers the region. Use **Start** next time or **Change region** if the subtitles move. This build is ad hoc signed. macOS may ask you to approve the first launch in **System Settings → Privacy & Security**.

To update, quit Subtitle Reader and replace it in **Applications** using the new DMG. Your saved region, settings, and installed voice packs carry over.

## Download voices

The lightweight DMG is about **2.4 MB**. Download a voice pack from inside Subtitle Reader. Each pack needs internet access for setup and reads subtitles offline once installed.

| In-app download | Voices |
| --- | --- |
| **Silero** | 4 Russian and 4 English voices. Setup also installs PyTorch. |
| **Kokoro** | 2 English voices. |
| **Qwen** | 1 Russian voice. The download is about 2 GB. |

To free up space, hover over an installed pack and click **×**. To import your own **Piper** voice, click **+** next to the matching Russian or English speaker button and select the `.onnx` file. Keep its matching `.onnx.json` file in the same folder. The first import downloads the Piper runtime.

## While playing or watching

| Feature | What it does |
| --- | --- |
| **Eight offline Silero voices** | Russian Kseniya, Xenia, Aidar, and Eugene, plus English Alex, Jamie, Emma, and Ryan. |
| **Automatic language selection** | Each subtitle and replay uses the chosen voice for its detected language. |
| **Two-line preview** | Shows both rows before reading. The OCR filter helps ignore signs and license plates. |
| **Adaptive playback** | Keeps dialogue in order, gradually speeds up when speech accumulates, and returns to your selected rate. |
| **Instant repeat** | Press **Control + Shift + R** to replay the last completed subtitle. |

## Build from source

Install the Xcode Command Line Tools and build the app:

```sh
./build.sh
```

The development app is built at `build/Subtitle Reader.app`. Run `./package.sh` to make the disk image.

Downloaded voice packs live in `~/Library/Application Support/Subtitle Reader/Voice Models/` and are available to both the installed app and the development build. For automated setup, `./setup-voices.sh silero`, `./setup-voices.sh kokoro`, and `./setup-voices.sh qwen` use the same installer as the app.

## License

The Subtitle Reader application code and project documentation are available under the [MIT License](LICENSE). Copyright © 2026 Vacho Aivazov.

## Third-party credits

The Silero voice pack downloads the original Russian and English [Silero Models](https://github.com/snakers4/silero-models) under **CC BY-NC-SA 4.0** for noncommercial use. It also installs Python Build Standalone, PyTorch, and their dependencies. See the [third-party notices](Licenses/README.md) for license details.

Subtitle Reader is an independent project inspired by the launch of [Grand Theft Auto VI](https://www.rockstargames.com/VI), a Rockstar Games title.
