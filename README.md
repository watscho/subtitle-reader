<p align="center"><img src="Assets/AppIcon.png" width="104" alt="Subtitle Reader icon"></p>

<h1 align="center">Subtitle Reader</h1>

<p align="center"><strong>Hear subtitles while you play games or watch movies.</strong><br>
Offline English and Russian subtitle reading for macOS.</p>

<p align="center"><a href="https://github.com/watscho/subtitle-reader/releases/latest/download/Subtitle-Reader.dmg">Download DMG</a> · <a href="https://github.com/watscho/subtitle-reader/releases/tag/v1.7.8">Version 1.7.8 (133)</a> · <a href="#get-started">Get started</a> · <a href="CHANGELOG.md">Changelog</a></p>

## Screenshots

<p align="center">
  <img src="docs/screenshots/main-window-dark.png" width="620" alt="Subtitle Reader in Game mode with capture controls, an English voice, offline voice packs and playback sliders">
</p>

<details>
<summary><strong>Character voices</strong> · Set playback levels</summary>

Open **Characters…** to choose a voice and playback level for each speaker. In the sample *Harbor Lights* profile, Maya speaks at full volume while the radio host plays in the background at 25%.

<p align="center">
  <img src="docs/screenshots/character-voices-dark.png" width="790" alt="Two approved speakers with Maya set to Foreground using VoxCPM2 and the radio host set to Background using Silero">
</p>
</details>

<details>
<summary><strong>Dialogue library</strong> · Review recordings</summary>

Open **Characters… → Dialogue library** and select a line. Under **Cached audio**, you can play the recording, export it as a WAV file or regenerate it with another voice.

<p align="center">
  <img src="docs/screenshots/dialogue-library-dark.png" width="780" alt="Dialogue catalogue with Maya’s line “Meet me at the lighthouse.” selected and its saved recording shown on the right">
</p>
</details>

<details>
<summary><strong>Offline voice packs</strong> · Preview voices</summary>

Click the gear beside an installed pack to hear samples and choose which voices appear in the menus across all profiles.

<p align="center">
  <img src="docs/screenshots/voice-packs-dark.png" width="430" alt="Silero voice pack with four English voices enabled and a play button beside each one">
</p>
</details>

<details>
<summary><strong>Voice settings</strong> · Test a phrase</summary>

Click the sliders button beside the selected voice to adjust pitch, speed and volume. Enter a test phrase and click **Play sample** to hear your changes before saving.

<p align="center">
  <img src="docs/screenshots/voice-settings-dark.png" width="490" alt="VoxCPM2 voice settings with automatic voice direction and an editable English test phrase">
</p>
</details>

## Inspired by the launch of GTA VI

Subtitle Reader started when **Grand Theft Auto VI** came out. During a chase or a fast cutscene, reading subtitles means looking away from the action. Subtitle Reader reads the dialogue already on your screen so you can keep watching the game.

Use it with **GTA VI through PS Remote Play** or another game visible on your Mac. Subtitle Reader detects whether each line is in English or Russian. In Game mode it can recognize named speakers and use different voices for main characters and background dialogue. Recognition and speech synthesis run locally. [Configure character voices and background audio](docs/game-mode.md)

### Subtitles in PS Remote Play

PS Remote Play video can look blurry or heavily compressed, especially when the connection is unstable. Small letters may be misread or missed entirely. **If the game has a subtitle size setting, choose a larger size.** Then check the preview in Subtitle Reader and redraw the capture region if the larger text extends outside it.

On a fresh installation, the built-in **GTA VI** profile opens in Game mode with **PS Remote Play OCR** enabled. For Russian dubbing, choose **Characters… → Ready-made profiles → Download and install**. You can also open a prepared `.srpack` file. To add local subtitles manually, choose **Characters… → Dialogue library → Import subtitles…**. Select your PS Remote Play window and mark the subtitle area on your Mac. You can change the OCR option in **Characters… → Settings**. [OCR comparison](docs/remote-play-ocr.md)

## Record and manage dialogue

Open **Characters… → Dialogue library** in your game profile. Both **Catalogue** and **Session history** show which lines already have audio. Select a line to listen to a recording, change its voice or model, or generate its first take. Use **Import…** for a line without audio or **Replace…** to substitute your own file for a saved take. To save a take outside the app, click **Export WAV…** beside its play button.

To fill gaps, choose **Without audio → Select all**, choose a model and click **Record selected**. The selection includes matching lines on every page. Both views remember the model for this game after you quit. Use **With audio** to review, regenerate or delete existing takes. [Dialogue library guide](docs/dialogue-library.md#cached-recordings)

## Watch movies without a Russian dub

If a movie or series has Russian subtitles and plays with its original audio, turn on the Russian subtitles in your player and select the subtitle area in Subtitle Reader. The app reads each line aloud in your chosen Russian voice over the original audio. Use the preview to check that macOS can capture the subtitles in your player.

## Minimum system requirements

| Requirement | Minimum for reading subtitles |
| --- | --- |
| Mac | Apple silicon (arm64), macOS 15.0 or later |
| Capture | Screen Recording permission for Subtitle Reader |
| Speech | An installed macOS voice or an optional voice pack for the subtitle language. Reading and synthesis work offline. |
| Storage | About 17 MB for the app. With the bilingual Silero pack and its runtime, the installed footprint is about 1 GB. Allow extra temporary space during installation and additional storage for other packs, imported subtitles and cached audio. |

The same requirements appear under **Subtitle Reader → About Subtitle Reader**.

## Get started

1. Open the `.dmg` from [Releases](https://github.com/watscho/subtitle-reader/releases/latest) and drag **Subtitle Reader** into **Applications**.
2. Enable subtitles in your game or video player and keep them visible on your Mac.
3. Choose an installed **macOS** voice, or download an optional pack under **Offline voice packs**. Use **EN** or **RU** in the upper-right corner to choose which language to configure. Select a voice and click the speaker button to hear a sample. Each language keeps its own voice.
4. Click **Window…** and choose the game, player, or browser window. When a subtitle appears in the live window preview, draw a box around it. Check the recognized text, then press **Enter** or click **Start reading**. Use **Screen region** to draw directly on a display.

In Game mode, Subtitle Reader can warm a selected TeraTTSv2 or Silero voice while you choose a capture source. With a saved source, it also checks the profile’s character assignments and warms VoxCPM2 when needed. **Warming up…** changes to **Ready** once recognition and the requested voices are prepared. You can start earlier and play matching recordings while a voice loads.

In Game mode, Start prewarms TeraTTSv2 when selected or assigned. All four voices share one worker. Each completed generation resets its idle timer to 60 seconds under normal memory pressure or 30 seconds during a warning. While dialogue continues, a selected TeraTTSv2 voice also stays ready when saved recordings cover the lines. During a memory warning, only its own speech resets the timer. VoxCPM2 also frees unused buffers after two seconds of inactivity. **Library recordings only** skips voice generation and voice warm-up. **Stop** releases idle engines immediately.

During a memory warning, Silero can stay ready for the next reply for up to five seconds after speaking. Critical memory pressure ends that grace period. At critical pressure, a running TeraTTSv2 game request can finish before the model unloads. New synthesis pauses and saved audio remains available. [Memory warnings and two-hour playback test](docs/research/performance-build119.md)

Window capture continues when another window covers the selected one. Keep the video playing and the source window unminimized. To use other browser tabs while watching, keep the video in a separate browser window. Switching tabs in the captured window changes its contents.

The preview and live reading automatically correct horizontally mirrored text in camera windows. **Start** reuses the active profile’s saved capture source and region when they match. Choose the window and draw the region again if the layout changes. This build is ad hoc signed. macOS may ask you to approve the first launch in **System Settings → Privacy & Security**.

To update, quit Subtitle Reader and replace it in **Applications** using the new DMG. Your saved region, character profiles, settings, and installed voice packs carry over.

To verify the [1.7.8 installer](https://github.com/watscho/subtitle-reader/releases/download/v1.7.8/Subtitle-Reader.dmg) saved in Downloads, run `shasum -a 256 ~/Downloads/Subtitle-Reader.dmg` in Terminal and compare the result with the [published SHA-256](docs/progress.md#verification-results).

## Download voices

The main window and character menus show all enabled voices for the selected language. Reopen Subtitle Reader after installing additional macOS voices. The track editor offers a shorter list of English system voices.

New profiles prefer TeraTTSv2 Female 1 (`ru_f1`) for Russian and VoxCPM2 Male for English, with VoxCPM2 speed at 1.15× and main volume at 130%. Existing profiles keep their saved choices.

If the preferred voice is missing or disabled, **Subtitle voices** shows **Fallback** beside the temporary voice. For Russian, the reader tries enabled TeraTTSv2 voices and then VoxCPM2 Female. For either language it can then use Silero Female 1, then the first enabled voice in that language. If none is available, the menu shows **Unavailable**. Installing and enabling the preferred voice restores it unless you chose another voice in the meantime.

Under **Offline voice packs**, installed packs come first. Each caption shows the approximate model size, excluding runtime dependencies. For Silero, the list shows both languages before installation and the installed languages afterwards. The selection window shows the size of any additional model files. Within each group, the suggested order for game dialogue is TeraTTSv2, VoxCPM2, VoiceDesign, Silero, Fish Audio, XTTS-v2, F5-TTS Russian and ESpeech, followed by Qwen and Kokoro. The single-language pack that matches **RU** or **EN** comes first among those last two. Hover over the **ⓘ** button for a short description or click it to keep the description open.

You can also download a voice pack from inside Subtitle Reader. Each pack needs internet access for setup and reads subtitles offline once installed. The app shows download progress by bytes, followed by a voice check. If you quit and reopen the app during setup, it reconnects to the active installation.

| In-app download | Russian voices | English voices | Model and delivery |
| --- | ---: | ---: | --- |
| **[TeraTTSv2 by TeraSpace](https://huggingface.co/TeraSpace/TeraTTSv2)** | 4 | — | Two female voices (`ru_f1`, `ru_f2`) and two male voices (`ru_m1`, `ru_m5`). About 915 MB including automatic stress marking. [Model terms](https://huggingface.co/TeraSpace/TeraTTSv2/blob/main/LICENSE) · [Open RAIL-M](https://huggingface.co/TeraSpace/TeraTTSv2/blob/main/LICENSE-OPENRAIL) |
| **VoiceDesign 1.7B** | 2 | 2 | One female and one male voice per language. About 2.3 GB, with per-line delivery cues and a 1.25× default in Game mode. |
| **VoxCPM2** | 2 | 2 | One female and one male voice per language. About 2.3 GB, with a 1.15× default relative to the tuned tempo. |
| **Fish Audio S2 Pro** | 2 | 2 | One female and one male voice per language. A 6.7 GB streaming model with a 1.00× default. [Fish Audio Research License](https://huggingface.co/fishaudio/s2-pro) |
| **[XTTS-v2](https://huggingface.co/coqui/XTTS-v2)** | 2 | — | One female and one male voice. A 1.9 GB streaming model that starts quickly and can mispronounce rare words. [Coqui Public Model License](https://huggingface.co/coqui/XTTS-v2/blob/main/LICENSE.txt), non-commercial use only |
| **[F5-TTS Russian](https://huggingface.co/Misha24-10/F5-TTS_RUSSIAN)** | 2 | — | One female and one male voice with automatic stress marking. About 1.9 GB. Prepares each phrase in full before it plays, so it suits lines recorded in advance. [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/), non-commercial use only |
| **[ESpeech RL-V2](https://huggingface.co/ESpeech/ESpeech-TTS-1_RL-V2)** | 2 | — | One female and one male voice. Works like F5-TTS with a different delivery. A 3.3 GB download, reduced to about 1.3 GB of voice weights after setup. [Apache 2.0](https://huggingface.co/ESpeech/ESpeech-TTS-1_RL-V2) |
| **Silero** | 4 | 4 | Two female and two male voices per language. About 148 MB for Russian, 57 MB for English or 205 MB for both. Setup also installs PyTorch. |
| **Kokoro** | — | 2 | Two female English voices. About 121 MB. |
| **Qwen** | 1 | — | One Russian female voice with calm, tense, and sharp delivery. About 2 GB and a 1.25× default in Game mode. |

Click a pack’s download button to hear its voices before installation. All 33 samples across the ten packs work offline. Switch languages where available, check the voices you want and click **Install**. Silero downloads a separate model for each selected language. The other packs share one download across their voices.

After installation, click the **Voice settings** gear beside the pack to change the list for all profiles. Unchecking a voice hides it and keeps the shared model on disk. If a saved voice is hidden, the reader can use another enabled voice in the same language until you enable it again.

The voice menus use the model name, voice type, and language, with a number when a pack has multiple voices of the same type. See the [earlier latency comparison for 23 voices](CHANGELOG.md#voice-latency).

To free up space, hover over an installed pack and click **×**. To import your own **Piper** voice, click **+** next to the matching Russian or English speaker button and select the `.onnx` file. Keep its matching `.onnx.json` file in the same folder. The first import downloads the Piper runtime.

## While playing or watching

| Feature | What it does |
| --- | --- |
| **Game profiles** | Select or create a profile in **Characters…** to restore its capture region, voices, and reading settings. **Transfer** shares a character pack or a complete profile. |
| **Automatic language selection** | Each subtitle and replay uses the chosen voice for its detected language. |
| **Subtitle region** | In Game mode, include the full height of overlapping subtitles. The reader groups wrapped lines by speaker and tracks a highlighted mission objective separately as it fades. |
| **Character voices** | Open **Characters…** to choose the profile and set its male and female defaults. **EN / RU** in either window changes the interface and the character roster together. In Game mode, enable speaker names in the game and include the labels in the capture region. Names are collected locally in the selected game profile. Approve an entry, give it an installed voice, or choose **Ignore** for an incorrect label. Unrecognized, ambiguous, and ignored names use the regular reader voice. |
| **Character playback** | In **Characters…**, each speaker can use automatic, foreground, background, or muted playback. Background voices use softened treble and a separate volume slider from 0% to 100% of the main voice level. The default is 25%. At 0%, background lines are left out of the speech queue. Auto uses normal volume. In any Game mode window preview, enable **Use speaker name** and frame the name shown by the game to bring the current NPC’s reply to the foreground and mix other passersby into the background. Each profile saves both boxes and the checkbox when you start reading. |
| **Merge duplicate names** | In **Characters…**, open **Merge** on the duplicate and select the name to keep. The selected character keeps their settings and recognizes the duplicate spelling on future subtitles. |
| **Prioritize character dialogue** | Enabled by default for GTA VI. During a backlog, the reader finishes the current line and can skip waiting chatter to make time for GTA cast members or characters explicitly set to Foreground. You can turn this off in **Characters…**. |
| **Game mode** | Dialogue still waiting three seconds after recognition is skipped and stays in history. Current playback finishes normally. After two seconds without visible dialogue, the reader keeps only the newest waiting line within the three-second limit. Highlighted objectives and manual repeats keep their place. |
| **Movie mode** | Reads all recognized lines in order, including after a scene ends. |
| **Playback speed** | Qwen and VoiceDesign share a Game-mode setting starting at 1.25×. VoxCPM2 starts at 1.15× relative to its tuned voice tempo, and Fish S2 Pro starts at 1.00×. The app saves these settings separately. In Game mode the standard speed control can accelerate speech by up to 80% when the next reply risks waiting a second or longer. The limit is 2×. |
| **Dialogue delivery** | Game mode shortens long pauses during automatic Silero playback and leaves saved recordings intact. It also shortens silence in Qwen and VoiceDesign audio. Russian VoiceDesign uses recent subtitle context to choose the delivery and includes pronunciation fixes for common words. The Russian female VoxCPM2 voice uses a warm conversational delivery with clearer articulation. |
| **Instant repeat** | Press **Control + Shift + R** to replay the last completed subtitle. |

Choose **Game** or **Movie** in the main window, even while reading. The app remembers the choice per profile. Hover over or click **ⓘ** for an explanation of both modes. Click the reset arrow by any slider to restore its default.

To diagnose a delayed line on your Mac, run the following command while reading. Playback entries give milliseconds from sampling the confirmed frame to enqueue, time waiting for the voice, time from the request to the first PCM buffer, and time to schedule that buffer for playback. For synthesis, `worker_ready` shows whether the voice worker was ready when playback requested the line. `expired_game_dialogue` entries count automatic Game-mode lines that passed their deadline.

```sh
log stream --info --predicate 'subsystem == "local.subtitlesreader.reader" AND category == "SpeechTiming"'
```

**PS Remote Play OCR** watches the selected window at 30 frames a second, reads a new caption on its first frame and otherwise samples at 8 Hz. It can keep up to two additional subtitle crops during slowdowns to catch brief replies. See the [Game mode guide](docs/game-mode.md) for speaker name matching and the [gameplay replay results](docs/research/performance-build123.md) for recognition and playback timings.

### Move a voiced profile to another Mac

**Ready-made profiles** offers two Russian dubs of GTA VI. In both, lines heard in several scenes [follow the scene](docs/dialogue-library.md#recordings-for-scenes).

| Profile | Recordings | Download | Free space during installation |
| --- | --- | --- | --- |
| **Profile 1** | 119,627, made for Subtitle Reader | 3.2 GB | 10 GB |
| **Profile 2 (new)** | 350,493, mostly from a third-party AI dub | 8.6 GB | 20 GB |

Pause the download and choose **Resume** after reopening the app or reconnecting. **Cancel download** removes the partial file. Subtitle Reader verifies the archive, installs it as a separate profile, and selects it when installation finishes. Both profiles require Subtitle Reader 1.7.7 or later.

Choose **Characters… → Transfer → Export profile…**. By default, the file includes characters, aliases, voice assignments and recorded lines with their audio. The profile name and reading settings are always included. Select the entire text catalogue, recognition history or capture settings separately. History includes raw OCR text and can contain names even if you exclude the character roster. Capture settings may include the window title, display and selected regions.

For a complete backup, click **Select all**. Click **Save…** and copy the single `.srpack` file to the other Mac.

Double-click the file on a Mac with Subtitle Reader installed or choose **Transfer → Import from file…**. Review the file counts and choose **New profile** or an existing game under **Import into**. Select the characters, recordings, catalogue text, history, reading settings and capture settings you want. Click **Import**. Install missing voice models separately to generate new lines.

When adding to an existing game, reading and capture settings start unchecked. When the language and exact text match, click **Compare recordings** to play each take under **Mine** and **From file**. Choose one side per line. **Keep mine for all** and **Use file for all** set the entire list, and you can still change individual lines afterwards. The default keeps local audio.

**Done** returns to the preview. Check the replacement count before clicking **Import**. Replacing a line replaces all its local takes with the takes from the file. Choose a new profile to keep both versions separately. Confirm any imported capture source on this Mac before reading.

## Build from source

Install the Xcode Command Line Tools and build the app:

```sh
./build.sh
```

`./build.sh` leaves only `build/Subtitle Reader.app` and removes any previous DMG. Run `./package.sh` to produce both the app and `build/Subtitle Reader.dmg`.

Each successful default build replaces the entire `build/` directory, including hidden files. Keep recordings and experiments in `samples/` or elsewhere. If compilation or packaging fails, the previous output stays in place.

For project status, source locations, and verification commands, see the [development documentation](docs/README.md).

Downloaded voice packs live in `~/Library/Application Support/Subtitle Reader/Voice Models/` and are available to both the installed app and the development build. For automated setup, run `./setup-voices.sh` with `terattsv2`, `silero`, `kokoro`, `qwen`, `qwen-design`, `voxcpm2`, `fish-s2-pro`, `xtts-v2`, `f5-tts-ru`, or `espeech` to use the same installer as the app.

## License

The Subtitle Reader application code and project documentation are available under the [MIT License](LICENSE). Copyright © 2026 Vacho Aivazov.

Voice models have separate terms. In particular, [Silero](https://github.com/snakers4/silero-models/blob/master/LICENSE) is licensed under CC BY-NC-SA 4.0, and [Fish Audio S2 Pro](https://huggingface.co/fishaudio/s2-pro) requires a separate commercial license. XTTS-v2 and F5-TTS Russian allow non-commercial use only. Before sharing a profile, check that you can redistribute its subtitles and recordings.

## Third-party credits

The Silero voice pack downloads the original Russian and English [Silero Models](https://github.com/snakers4/silero-models). It also installs Python Build Standalone, PyTorch, and their dependencies. See the [third-party notices](Licenses/README.md) for model sources and license details.

Subtitle Reader is an independent project inspired by the launch of [Grand Theft Auto VI](https://www.rockstargames.com/VI), a Rockstar Games title.
