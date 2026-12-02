# Character voices in Game mode

1. Enable subtitles and speaker names in the game. Choose **Game** mode in Subtitle Reader.
2. With PS Remote Play, select its window and wait for dialogue in the preview. Draw a capture region that includes speaker names and all rows of overlapping subtitles.
3. Open **Characters…**, select your profile, and set the default male and female voices. **EN / RU** in either window changes the interface and the character roster together.

Subtitle Reader adds confirmed speaker names to **New**. Approve a character to keep the entry in **Approved**, or select an installed voice in that row. **Ignore name** moves an incorrect OCR label to **Ignored names** and reads its lines with the regular reader voice. **Restore name** returns it to **New**. Use **Muted** to skip a character’s lines.

## Switch games

Use the profile picker or **+** in **Characters…** to select or create a profile. Open **Characters… → Settings** to rename a profile, preview its speaker format, and turn on **PS Remote Play OCR**. Each profile remembers the capture region, reading mode, RU and EN voices, speed, volume, background mix, character settings and OCR options. Interface language and installed voice packs apply across games. When you upgrade from 1.3.0, your active profile inherits its saved display region.

During reading, selecting another profile clears the previous game's audio and resumes from the saved source. A window is matched by its application and title. If the matching window is missing or ambiguous, or the crop no longer fits, choose the source and confirm the subtitle box. When reading is stopped, choose a profile and press **Start** when ready.

In Game mode, **Warming up…** appears when the app opens. **Ready** means recognition and the selected voice backends have finished preparing. Press **Start** to capture subtitles. If you press it early, the reader finishes preparation automatically. **Stop** cancels the pending start. [Startup measurements](remote-play-audio.md#ready-indicator)

## GTA VI starter cast

GTA VI is selected on first launch in Game mode with **PS Remote Play OCR** and **Prioritize character dialogue** enabled. In **Characters… → Dialogue library**, follow **GTA VI subtitles on GitHub** and use **Code → Download ZIP**. Then select **Import Russian and English…** and choose the ZIP or a folder containing `en-US.tsv` and `ru-RU.tsv`. Both languages and the speaker names are imported into the selected profile. The dump is credited to CyberLeek. [Subtitle source](https://github.com/psviethoa/gta6-text-lang)

Open **Dialogue library** to browse the indexed subtitles. Choose a capture source and subtitle area on your Mac. You can add more dialogue sources through **Dialogue library → Import TSV…**. Session history and generated audio are stored locally as you play.

Nine starter characters appear under **Characters… → Approved**. Additional names from the archive are available under **New** after import. Short subtitle labels such as “Jason” and “Roxy” and their full names route to the same character within each language. Each uses the default male or female voice until you assign a personal voice. Updating an existing profile keeps your voice choices, approval decisions and muted characters. The reader continues to collect new names during play. [Rockstar character profiles](https://www.rockstargames.com/VI/only-in-leonida/jason) · [Rockstar credits](https://www.rockstargames.com/VI/credits)

## Speaker labels and routing

In **Characters… → Settings**, choose a format and type a sample line to check which part is the speaker and which part will be spoken. Built-in formats include `Jason: Go!`, `[Jason] Go!` and `Jason — Go!`. A custom expression matches a whole line with named groups `speaker` and `text`, for example `(?<speaker>[^|]+)\s*\|\s*(?<text>.+)`.

In **Characters**, the automatic gender estimate uses the local name dictionary. An unknown name uses the reader voice for its subtitle language. You can override the estimate or assign a specific voice. Search includes aliases, and the gender, voice assignment and playback filters work together with status and language.

## Share a character pack or a profile

Open **Characters… → Transfer** to export or import a JSON file. A character pack includes names, aliases, routing decisions, voice references and the speaker format. It omits sample dialogue and capture settings. Import it into an existing profile, review new names, and resolve any conflicting aliases. Existing local decisions take precedence. You can choose whether to adopt the pack’s speaker format.

A full profile includes game settings, capture and the roster. Import creates a separate copy. Confirm its source on this Mac before reading. Missing voice references remain saved, and an installed voice of the same language can read until you pick a replacement or install the desired voice.

## Combine duplicate names

Open **Merge with…** on the duplicate and select the name you want to keep. The list includes characters in the same game profile and subtitle language. The selected character keeps their name, voice, playback mode, and approval status. The other spelling appears under that character and can still be found with the search field.

## Mix foreground and background voices

The **Playback** menu controls each character. **Auto** uses normal speech volume by default. **Foreground** uses the main voice level, and **Background** uses softened treble and the background slider. **Muted** skips the character's lines.

In Game mode with the GTA VI preset, choose the game window. The preview shows the subtitle area and the suggested NPC name area in the lower right. The L2 option starts unchecked each time you choose a window. Enable it beside **Start reading** to adjust the name area. The info button explains how matching works. Start reading to save your choice for that window. Starting again from the main window reuses it.

With L2 enabled, the reader compares the on-screen target name with the speaker at the start of each caption. A match uses the main volume, including for a character normally set to Background. Other passersby on Auto use the background mix. Muted characters stay silent and the main GTA cast on Auto keeps foreground priority.

To change several characters together, open **New** or **Approved**, tick their names, and choose a mode from **Set playback**. The count shows how many characters the action will affect. If a filter hides a selected entry, its checkbox clears. Switching the profile or language clears the selection. Each character keeps their personal voice when you change the group's playback mode.

Drag an edge or corner of the **Characters** window to see more entries. Search and filters stay above the scrolling list. Hover over or click the info button beside **Set playback** for a description of the four modes.

**Background voice volume** is relative to the main voice level and starts at **25%**. At **0%**, Subtitle Reader skips new background lines, removes waiting background lines, and stops a background line already playing. The reset arrow restores **25%** for the selected profile.

**Prioritize character dialogue** is on by default for GTA VI. The reader finishes the current line. When waiting dialogue would delay a GTA cast member or an explicitly foreground character beyond about three seconds, it keeps the most recent preceding lines that can fit. Objectives keep their places. An L2 match brings an NPC to foreground volume for that exchange. With ordinary spacing the queue reads the conversation in order.

When **PS Remote Play OCR** is enabled, the active capture samples at 8 Hz. See the [capture timings](remote-play-audio.md#window-capture-with-speech-at-5-and-8-hz) and [NPC replay results](npc-dialogue-audio.md) for the recording setup and trade-offs.

## Diagnose playback delay

The local system log shows separate timings for capture, queue wait, the first PCM buffer, and scheduling it for playback. It records the voice identifier and millisecond values.

```sh
log stream --info --predicate 'subsystem == "local.subtitlesreader.reader" AND category == "SpeechTiming"'
```

During development, a standalone replay of one crowded GTA VI scene reached audio scheduling for a foreground line in **0.55 s** with priority enabled and **3.83 s** with priority disabled. Both runs used warm VoiceDesign at 1.25×. The priority run skipped one waiting crowd line. These timings start when a subtitle has been confirmed and end when the first buffer is scheduled. [Warm synthesis results for all built-in voices](../CHANGELOG.md#voice-latency)

The Remote Play tests also measure time from the first visible subtitle to OCR confirmation and playback. The window-capture test runs recognition and synthesis together on a timed replay of GTA dialogue. [OCR quality and timing](remote-play-ocr.md) · [Queue and playback timing](remote-play-audio.md)
