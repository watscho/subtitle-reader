<p align="center"><img src="Assets/AppIcon.png" width="104" alt="Subtitle Reader icon"></p>

<h1 align="center">Subtitle Reader</h1>

<p align="center"><strong>Hear subtitles while you play games or watch movies.</strong><br>
Offline English and Russian subtitle reading for macOS.</p>

<p align="center"><a href="https://github.com/watscho/subtitle-reader/releases/latest/download/Subtitle-Reader.dmg">Download for Mac (DMG)</a> · <a href="CHANGELOG.md">Changelog</a></p>

## Inspired by the launch of GTA VI

Subtitle Reader started when **Grand Theft Auto VI** came out. During a chase or a fast cutscene, reading subtitles means looking away from the action. Subtitle Reader reads the dialogue already on your screen so you can keep watching the game.

Use it with **GTA VI through PS Remote Play** or another game visible on your Mac. Subtitle Reader detects whether each line is in English or Russian. In Game mode it can recognize named speakers and use different voices for main characters and background dialogue. Recognition and speech synthesis run locally. [Configure character voices and background audio](docs/game-mode.md)

### Subtitles in PS Remote Play

PS Remote Play video can look blurry or heavily compressed, especially when the connection is unstable. Small letters may be misread or missed entirely. **If the game has a subtitle size setting, choose a larger size.** Then check the preview in Subtitle Reader and redraw the capture region if the larger text extends outside it.

On a fresh installation, the built-in **GTA VI** profile opens in Game mode with **PS Remote Play OCR** enabled. In **Characters… → Dialogue library**, the GTA VI source link opens the subtitle repository. Choose **Code → Download ZIP** on GitHub, then choose **Import subtitles…** in the profile and select the ZIP or its extracted folder. Select your PS Remote Play window and mark the subtitle area on your Mac. You can change the OCR option in **Characters… → Settings**. [OCR comparison](docs/remote-play-ocr.md)

## Record and manage dialogue

Open **Characters… → Dialogue library** in your game profile. Both **Catalogue** and **Session history** show which lines already have audio. Select a line to listen to a recording, change its voice or model, or generate its first take. Use **+** to import your own recording for the line. To save a take outside the app, click **Export WAV…** beside its play button.

To fill gaps, choose **Without audio → Select all**, choose a model and click **Record selected**. The selection includes matching lines on every page. Both views remember the model for this game after you quit. Use **With audio** to review, regenerate or delete existing takes. [Dialogue library guide](docs/dialogue-library.md#cached-recordings)

## Watch movies without a Russian dub

If a movie or series has Russian subtitles and plays with its original audio, turn on the Russian subtitles in your player and select the subtitle area in Subtitle Reader. The app reads each line aloud in your chosen Russian voice over the original audio. Use the preview to check that macOS can capture the subtitles in your player.

## Minimum system requirements

| Requirement | Minimum for reading subtitles |
| --- | --- |
| Mac | Apple silicon (arm64), macOS 15.0 or later |
| Capture | Screen Recording permission for Subtitle Reader |
| Speech | An installed macOS voice or an optional voice pack for the subtitle language. Reading and synthesis work offline. |
| Storage | About 10 MB for the app. With the bilingual Silero pack and its runtime, the installed footprint is about 1 GB. Allow extra temporary space during installation and additional storage for other packs, imported subtitles and cached audio. |

The same requirements appear under **Subtitle Reader → About Subtitle Reader**.

## Get started

1. Open the `.dmg` from [Releases](https://github.com/watscho/subtitle-reader/releases/latest) and drag **Subtitle Reader** into **Applications**.
2. Enable subtitles in your game or video player and keep them visible on your Mac.
3. Choose an installed **macOS** voice, or download an optional pack under **Offline voice packs**. Choose a voice for each language and click a speaker button to hear a sample. Click **EN** or **RU** in the upper-right corner to change the interface language.
4. Click **Window…** and choose the game, player, or browser window. When a subtitle appears in the live window preview, draw a box around it. Check the recognized text, then press **Enter** or click **Start reading**. Use **Screen region** to draw directly on a display.

In Game mode, **Ready** means recognition is prepared. Speech starts from a matching saved recording when available. A new line loads only the voice engine it needs. An engine unloads after 60 seconds without generation, even while recordings play. The first new line after that pause can take a few seconds to start. The reader shows when the voice model is loading and when speech generation begins. **Stop** releases idle engines immediately. If macOS remains critically low on memory after cleanup, the reader skips unfinished live speech and plays saved audio until memory recovers. [Voice memory and playback fixes](docs/research/voice-memory-postmortem.md)

Window capture continues when another window covers the selected one. Keep the video playing and the source window unminimized. To use other browser tabs while watching, keep the video in a separate browser window. Switching tabs in the captured window changes its contents.

The preview and live reading automatically correct horizontally mirrored text in camera windows. **Start** reuses the active profile’s saved capture source and region when they match. Choose the window and draw the region again if the layout changes. This build is ad hoc signed. macOS may ask you to approve the first launch in **System Settings → Privacy & Security**.

To update, quit Subtitle Reader and replace it in **Applications** using the new DMG. Your saved region, character profiles, settings, and installed voice packs carry over.

## Download voices

English macOS voice menus offer Samantha (US), Daniel (UK) and Tessa (South Africa) when installed, using the highest installed quality of each. If none are installed, the menu offers one available English system voice. A previously assigned voice stays visible for that selection. Russian voices and downloaded packs remain available as before. They support pitch, speed and volume, and work without downloading a pack. To use newly installed system voices, reopen Subtitle Reader.

You can also download a voice pack from inside Subtitle Reader. Each pack needs internet access for setup and reads subtitles offline once installed. The app shows download progress by bytes, followed by a voice check. If you quit and reopen the app during setup, it reconnects to the active installation.

| In-app download | Russian voices | English voices | Model and delivery |
| --- | ---: | ---: | --- |
| **VoiceDesign 1.7B** | 2 | 2 | One female and one male voice per language. About 2.3 GB, with per-line delivery cues and a 1.25× default in Game mode. |
| **VoxCPM2** | 2 | 2 | One female and one male voice per language. About 2.3 GB, with a 1.15× default relative to the tuned tempo. |
| **Fish Audio S2 Pro** | 2 | 2 | One female and one male voice per language. A 6.7 GB streaming model with a 1.00× default. [Fish Audio Research License](https://huggingface.co/fishaudio/s2-pro) |
| **Silero** | 4 | 4 | Two female and two male voices per language. Setup also installs PyTorch. |
| **Kokoro** | — | 2 | Two female English voices. |
| **Qwen** | 1 | — | One Russian female voice with calm, tense, and sharp delivery. About 2 GB and a 1.25× default in Game mode. |

The voice menus use the model name, voice type, and language, with a number when a pack has multiple voices of the same type. See the [latency comparison for all 23 built-in voices](CHANGELOG.md#voice-latency).

To free up space, hover over an installed pack and click **×**. To import your own **Piper** voice, click **+** next to the matching Russian or English speaker button and select the `.onnx` file. Keep its matching `.onnx.json` file in the same folder. The first import downloads the Piper runtime.

## While playing or watching

| Feature | What it does |
| --- | --- |
| **Game profiles** | Select or create a profile in **Characters…** to restore its capture region, voices, and reading settings. **Transfer** shares a character pack or a complete profile. |
| **Automatic language selection** | Each subtitle and replay uses the chosen voice for its detected language. |
| **Subtitle region** | In Game mode, include the full height of overlapping subtitles. The reader groups wrapped lines by speaker and tracks a highlighted mission objective separately as it fades. |
| **Character voices** | Open **Characters…** to choose the profile and set its male and female defaults. **EN / RU** in either window changes the interface and the character roster together. In Game mode, enable speaker names in the game and include the labels in the capture region. Names are collected locally in the selected game profile. Approve an entry, give it an installed voice, or choose **Ignore** for an incorrect label. Unrecognized, ambiguous, and ignored names use the regular reader voice. |
| **Character playback** | In **Characters…**, each speaker can use automatic, foreground, background, or muted playback. Background voices use softened treble and a separate volume slider from 0% to 100% of the main voice level. The default is 25%. At 0%, background lines are left out of the speech queue. Auto uses normal volume. In the GTA VI window preview you can enable the L2 name area to bring the current NPC’s reply to the foreground and mix other passersby into the background. |
| **Merge duplicate names** | In **Characters…**, open **Merge** on the duplicate and select the name to keep. The selected character keeps their settings and recognizes the duplicate spelling on future subtitles. |
| **Prioritize character dialogue** | Enabled by default for GTA VI. During a backlog, the reader finishes the current line and can skip waiting chatter to make time for GTA cast members or characters explicitly set to Foreground. You can turn this off in **Characters…**. |
| **Game mode** | If dialogue falls three seconds behind, the reader finishes the current line and keeps a recent stretch of dialogue. It drops more older lines from longer queues. After two seconds without visible dialogue, it keeps the last waiting line. Highlighted objectives and manual repeats stay in the queue. |
| **Movie mode** | Reads all recognized lines in order, including after a scene ends. |
| **Playback speed** | Qwen and VoiceDesign share a Game-mode setting starting at 1.25×. VoxCPM2 starts at 1.15× relative to its tuned voice tempo, and Fish S2 Pro starts at 1.00×. The app saves these settings separately. Voices using the standard setting can speed up by up to 50% during overlaps, capped at 2×. |
| **Dialogue delivery** | Game mode shortens silence in Qwen and VoiceDesign audio. Russian VoiceDesign uses recent subtitle context to choose the delivery and includes pronunciation fixes for common words. The Russian female VoxCPM2 voice uses a warm conversational delivery with clearer articulation. |
| **Instant repeat** | Press **Control + Shift + R** to replay the last completed subtitle. |

Choose **Game** or **Movie** in the main window, even while reading. The app remembers the choice per profile. Hover over or click **ⓘ** for an explanation of both modes. Click the reset arrow by any slider to restore its default.

To diagnose a delayed line on your Mac, run the following command while reading. Each entry gives milliseconds from sampling the confirmed frame to enqueue, time waiting for the voice, time from the synthesis request to the first PCM buffer, and time to schedule that buffer for playback. The log contains the voice ID and timings.

```sh
log stream --info --predicate 'subsystem == "local.subtitlesreader.reader" AND category == "SpeechTiming"'
```

**PS Remote Play OCR** samples the selected window at 8 Hz during reading. See the [Game mode guide](docs/game-mode.md) for the GTA VI L2 box and the [benchmark reports](docs/README.md) for measurements and verification.

## Build from source

Install the Xcode Command Line Tools and build the app:

```sh
./build.sh
```

The development app is built at `build/Subtitle Reader.app`. Run `./package.sh` to update `build/Subtitle Reader.dmg`.

For project status, source locations, and verification commands, see the [development documentation](docs/README.md).

Downloaded voice packs live in `~/Library/Application Support/Subtitle Reader/Voice Models/` and are available to both the installed app and the development build. For automated setup, run `./setup-voices.sh` with `silero`, `kokoro`, `qwen`, `qwen-design`, `voxcpm2`, or `fish-s2-pro` to use the same installer as the app.

## License

The Subtitle Reader application code and project documentation are available under the [MIT License](LICENSE). Copyright © 2026 Vacho Aivazov.

## Third-party credits

The Silero voice pack downloads the original Russian and English [Silero Models](https://github.com/snakers4/silero-models) under **CC BY-NC-SA 4.0** for noncommercial use. It also installs Python Build Standalone, PyTorch, and their dependencies. See the [third-party notices](Licenses/README.md) for license details.

Subtitle Reader is an independent project inspired by the launch of [Grand Theft Auto VI](https://www.rockstargames.com/VI), a Rockstar Games title.
