<p align="center"><img src="Assets/AppIcon.png" width="104" alt="Subtitle Reader icon"></p>

<h1 align="center">Subtitle Reader</h1>

<p align="center"><strong>Hear subtitles while you play games or watch movies.</strong><br>
Offline English and Russian subtitle reading for macOS.</p>

<p align="center"><a href="https://github.com/watscho/subtitle-reader/releases/latest">Download for Mac</a></p>

## Inspired by the launch of GTA VI

Subtitle Reader started when **Grand Theft Auto VI** came out. During a chase or a fast cutscene, reading subtitles means looking away from the action. Subtitle Reader reads the dialogue already on your screen so you can keep watching the game.

Use it with **GTA VI through PS Remote Play** or another game visible on your Mac. Subtitle Reader detects whether each line is in English or Russian and uses the voice you chose for that language. Recognition and speech synthesis run locally.

## Watch movies without a Russian dub

If a movie or series has Russian subtitles and plays with its original audio, turn on the Russian subtitles in your player and select the subtitle area in Subtitle Reader. The app reads each line aloud in your chosen Russian voice over the original audio. Use the preview to check that macOS can capture the subtitles in your player.

## Get started

**Requirements:** Apple Silicon Mac, macOS 15 or later, and screen recording permission.

1. Open the `.dmg` from [Releases](https://github.com/watscho/subtitle-reader/releases/latest) and drag **Subtitle Reader** into **Applications**.
2. Enable subtitles in your game or video player and keep them visible on your Mac.
3. Choose a **Russian voice** and an **English voice**. Use the speaker buttons to hear a sample. **Interface language** switches the app between English and Russian independently.
4. Click **Select region**, draw a box around the subtitles, and check the preview. Press **Enter** or click **Start reading**.

The app remembers the region. Use **Start** next time or **Change region** if the subtitles move. This build is ad hoc signed. macOS may ask you to approve the first launch in **System Settings → Privacy & Security**.

## While playing or watching

| Feature | What it does |
| --- | --- |
| **Eight offline voices** | Russian Kseniya, Xenia, Aidar, and Eugene, plus English Alex, Jamie, Emma, and Ryan. |
| **Automatic language selection** | Each subtitle and replay uses the chosen voice for its detected language. |
| **Two-line preview** | Shows both rows before reading. The OCR filter helps ignore signs and license plates. |
| **Adaptive playback** | Keeps dialogue in order, gradually speeds up when speech accumulates, and returns to your selected rate. |
| **Instant repeat** | Press **Control + Shift + R** to replay the last completed subtitle. |

## Build from source

Install the Xcode Command Line Tools and [uv](https://docs.astral.sh/uv/), then set up the local speech runtime:

```sh
mkdir -p .silero
uv venv --python 3.14.7 .silero/venv
uv pip install --python .silero/venv/bin/python 'torch==2.15.0'
curl -fL https://models.silero.ai/models/tts/ru/v5_6_ru.pt -o .silero/v5_6_ru.pt
curl -fL https://models.silero.ai/models/tts/en/v3_en.pt -o .silero/v3_en.pt
./build.sh
```

The development app is built at `build/Subtitle Reader.app` and reads its models from `.silero/` in the project. To make a portable disk image, run `./package.sh /path/to/standalone-python` with a Python Build Standalone distribution matching the development runtime.

## License

The Subtitle Reader application code and project documentation are available under the [MIT License](LICENSE). Copyright © 2026 Vacho Aivazov.

## Third-party credits

Audio is synthesized by [Silero Models](https://github.com/snakers4/silero-models). The original Russian and English models are bundled under **CC BY-NC-SA 4.0** for noncommercial use. The installer also contains CPython, Python Build Standalone, PyTorch, and their dependencies. See the [third-party notices](Licenses/README.md) for licenses and where their full texts are shipped.

Subtitle Reader is an independent project inspired by the launch of [Grand Theft Auto VI](https://www.rockstargames.com/VI), a Rockstar Games title.
