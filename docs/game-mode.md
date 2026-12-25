# Character voices in Game mode

1. Enable subtitles and speaker names in the game. Choose **Game** mode in Subtitle Reader.
2. With PS Remote Play, select its window and wait for dialogue in the preview. Draw a capture region that includes speaker names and all rows of overlapping subtitles.
3. Open **Characters…**, select your profile, and set the default male and female voices. **EN / RU** in either window changes the interface, the single voice row in the main window and the character roster together. Both default menus and each character card offer all installed voices for that language. **Auto** prefers TeraTTSv2 for Russian characters (female `ru_f1` or male `ru_m1` when all four voices are enabled). For English or when no matching TeraTTSv2 voice is enabled, it prefers VoxCPM2 and then VoiceDesign. Explicit profile and character assignments take priority.

Subtitle Reader adds confirmed speaker names to **New**. Approve a character to keep the entry in **Approved**, or select an installed voice in that row. **Ignore** moves an incorrect OCR label to **Ignored names** and reads its lines with the regular reader voice. **Restore name** returns it to **New**. Use **Muted** to skip a character’s lines.

## Switch games

Use the profile picker or **+** in **Characters…** to select or create a profile. Open **Characters… → Settings** to rename a profile, preview its speaker format, and turn on **PS Remote Play OCR**. Each profile remembers the capture region, reading mode, RU and EN voices, speed, volume, background mix, character settings and OCR options. Interface language and installed voice packs apply across games. When you upgrade from 1.3.0, your active profile inherits its saved display region.

During reading, selecting another profile clears the previous game's audio and resumes from the saved source. A window is matched by its application and title. If the matching window is missing or ambiguous, or the crop no longer fits, choose the source and confirm the subtitle box. When reading is stopped, choose a profile and press **Start** when ready.

In Game mode, **Ready** after warm-up means recognition and the voices requested for preparation have finished loading. Press **Start** to capture subtitles. When you start from the preview, the reader can reuse its idle OCR helper. With **PS Remote Play OCR** on and no preparation in progress, recognition can start on the first live frame. A cold Vision startup can still take up to 60 seconds. [Startup and recovery](remote-play-ocr.md#recovery-after-a-stalled-request) **Stop** cancels the pending start and releases idle voice engines. A matching recording plays from disk. In Game mode, a selected TeraTTSv2 worker warms at Start even during a memory warning. It unloads after 60 idle seconds normally or 30 during a warning. Each completed generation restarts the timer. Cached lines and other voices do not renew it. Critical pressure blocks new generation and releases Tera after any active game request finishes. Other engines may skip unfinished live speech if critical pressure persists. Saved recordings remain available. [Memory warnings and sustained playback](research/performance-build119.md)

## GTA VI starter cast

GTA VI is selected on first launch in Game mode with **PS Remote Play OCR** and **Prioritize character dialogue** enabled. For the [Russian dub](../README.md#move-a-voiced-profile-to-another-mac), choose **Characters… → Ready-made profiles → Download and install**. You can also open a prepared `.srpack` file. For a local subtitle archive, use **Characters… → Dialogue library → Import subtitles…** and choose the ZIP or a folder containing `en-US.tsv` and `ru-RU.tsv`. Both languages and the speaker names are imported into the selected profile. The dump is credited to CyberLeek. [Subtitle source](https://github.com/psviethoa/gta6-text-lang)

Open **Dialogue library** to browse the indexed subtitles. Choose a capture source and subtitle area on your Mac. You can add more dialogue sources through **Dialogue library → Import subtitles…**. Session history and generated audio are stored locally as you play.

Nine starter characters appear under **Characters… → Approved**. Additional names from the archive are available under **New** after import. Short subtitle labels such as “Jason” and “Roxy” and their full names route to the same character within each language. Each uses the default male or female voice until you assign a personal voice. Updating an existing profile keeps your voice choices, approval decisions and muted characters. The reader continues to collect new names during play. [Rockstar character profiles](https://www.rockstargames.com/VI/only-in-leonida/jason) · [Rockstar credits](https://www.rockstargames.com/VI/credits)

## Speaker labels and routing

In **Characters… → Settings**, choose a format and type a sample line to check which part is the speaker and which part will be spoken. Built-in formats include `Jason: Go!`, `[Jason] Go!` and `Jason — Go!`. A custom expression matches a whole line with named groups `speaker` and `text`, for example `(?<speaker>[^|]+)\s*\|\s*(?<text>.+)`.

In **Characters**, the automatic gender estimate uses the local name dictionary. An unknown name uses the reader voice for its subtitle language. You can override the estimate or assign a specific voice. Search includes aliases, and the gender, voice assignment and playback filters work together with status and language.

## Share a character pack or a profile

Open **Characters… → Transfer** to share a character pack as JSON or a [profile with audio](dialogue-library.md#transfer) as a single `.srpack` file. A character pack includes names, aliases, routing decisions, voice references and the speaker format. It omits sample dialogue and capture settings. Choose a new or existing profile, review new names and resolve any conflicting aliases. Existing local decisions take precedence. You can choose whether to adopt the pack’s speaker format.

Profile export selects characters and recorded lines by default. Use **Select all** to include the entire dialogue catalogue, capture settings and OCR history. Choose which parts to import into a new or existing profile. Existing profiles retain their reading and capture settings unless you select those options. For matching language and text, **Compare recordings** plays both versions. Keep local takes by default or select incoming audio per line or for all matches. Confirm any imported source on this Mac before reading. Missing voice references remain saved, and an installed voice of the same language can read until you pick a replacement or install the desired voice.

## Combine duplicate names

Open **Merge** on the duplicate and select the name you want to keep. The list includes characters in the same game profile and subtitle language. The selected character keeps their name, voice, playback mode, and approval status. The other spelling appears under that character and can still be found with the search field.

## Mix foreground and background voices

The **Playback** menu controls each character. **Auto** uses normal speech volume by default. **Foreground** uses the main voice level, and **Background** uses softened treble and the background slider. **Muted** skips the character's lines.

In Game mode, choose **Window…** for any game profile. Draw the subtitle area and enable **Use speaker name** beside **Start reading**. Drag the dashed box over the name of the character you are talking to (next to L2 in GTA VI). Drag a corner to resize it. Keep action prompts outside this box. The game must show a name both in the box and at the start of the subtitle for matching to work.

**Start reading** saves both boxes and the checkbox in the current profile. Reopening the same window restores them. Turning matching off keeps the name box for later. New selections start with matching off. Movie mode and screen region capture do not use the name box.

A match uses the main volume, including for a character normally set to Background. Other passersby on Auto use the background mix. Muted characters stay silent and the main GTA cast on Auto keeps foreground priority.

To change several characters together, open **New** or **Approved**, tick their names, and open **Actions**. Choose **Playback** to set a mode, **Voice** to assign one voice or restore Auto, or **Approve** or **Ignore** to move the checked names. Assigning a voice also approves new names. A confirmation shows the chosen action and the number of checked characters before applying it. Cancel keeps their settings and the current selection. If a filter hides a selected entry, its checkbox clears. Switching the profile or language clears the selection. Each character keeps their personal voice when you change the group's playback mode.

Choose **Characters… → Settings → Delete profile…** to remove the selected profile. The confirmation shows its saved name. Its catalogue, history and audio files move to the Trash. Other profiles and installed voices remain available. Create another profile first if only one remains.

The character window manages the roster for the current interface language. The name menu, search, reset, delete and TSV sync use that roster. Where an imported name uses the other alphabet, the UI uses a local alias, a known spelling or a transliteration. The original name remains available for recognition and search.

Each character card starts with its selection checkbox, name and gender. Merge, Approve and Ignore stay on the right. Playback and voice appear below. The link at the bottom opens that character’s dialogue and appearances.

Drag an edge or corner of the **Characters** window to see more entries. Search and filters stay above the scrolling list. Hover over or click the info button beside **Actions** for a description of the four modes.

**Background voice volume** is relative to the main voice level and starts at **25%**. At **0%**, Subtitle Reader skips new background lines, removes waiting background lines, and stops a background line already playing. The reset arrow restores **25%** for the selected profile.

**Prioritize character dialogue** is on by default for GTA VI. The reader finishes the current line. Waiting background speech yields to a GTA cast member or explicitly foreground character. The reader keeps other recent preceding lines when they fit within the deadlines of the waiting replies. Objectives keep their places. An L2 match brings an NPC to foreground volume for that exchange. In Game mode, waiting dialogue expires three seconds after the confirming frame and stays in history. This deadline also applies when character priority is off. Hover over or click the **ⓘ** button beside the checkbox for an explanation in the current interface language.

With **PS Remote Play OCR** on, the preview samples at 5 Hz. Live reading starts on the first frame with a new caption and otherwise samples at 8 Hz. When recognition falls behind, the reader can save two additional subtitle crops with their matching NPC name areas. A crop older than 650 ms is skipped before recognition. Very short lines can still disappear during a longer stall. [Brief captions and delayed frames](remote-play-ocr.md#brief-subtitles-and-delayed-frames) · [NPC replay results](npc-dialogue-audio.md)

## Diagnose playback delay

[LinePlayer.swift](../Sources/LinePlayer.swift) changes tempo and pitch with Apple's time and pitch unit, whose output is 75–85 ms behind its input. The player runs the unit through this delay before the first sound of a line, so speech starts with its first word at any speed. If a recording arrives in parts, playback waits for the next part without inserting silence into the unit. When the output device changes, the line continues on the new one. [Measurements](research/subtitle-to-sound-dec25.md#where-the-time-went)

For voices using the standard speed control, Game mode speeds up only when a waiting reply would otherwise start late. A reply may start up to 1.25 seconds after its subtitle appears without affecting the current line. If the current line would take longer, the reader raises the speed just enough for that reply and for the ones behind it. It uses the duration of the current recording when available and the time each reply has already waited. A waiting objective, or background speech with priority enabled, does not speed up the current line.

The rate settles on the required value and stops at 2×. A slower setting limits the increase to 80% of the selected rate. When nobody is waiting, the speed returns to normal in about a second. The reader lets the current recording finish and keeps the three-second expiry for pending replies. [Comparison with build 131](research/dialogue-pace-dec25.md)

In a Russian dialogue, the reader does not speak shop signs and misread text in Latin letters, such as `LEONIDA AUTO` or `...NE NE NE`. They remain in the history. A line that also has Cyrillic letters, or that the imported Russian game text contains, goes to the Russian voice. So does a drawn-out exclamation such as «А-а-а!» read entirely in Latin letters. English speech starts after two English sentences in a row or an English line with a speaker's name. The rule applies after three Russian lines and for two minutes after the last one. [DialogueLanguage.swift](../Sources/DialogueLanguage.swift) · [Tests](../Tests/DialogueLanguageTests.swift)

A ready, idle Silero process can prepare the next confirmed foreground line while the current voice plays. This requires normal memory pressure, more than 80 ms of estimated audio remaining and no competing generation task. Replay, objectives, library-only playback and background parts are excluded. The reader uses the duration of a cached or prepared recording to estimate the work in the queue. It checks the selected track, voice and cache key again at playback time. Until then, the recording is temporary. A correction, a change of plan, a memory warning or Stop can discard it. [Build 118 comparison](research/performance-build118.md)

At a memory warning, the reader keeps an active Silero voice available for up to five seconds after the current line ends. Another live request can reuse it during this interval. Cache playback cannot extend the interval. Stop and a critical memory signal cancel it immediately. [Warning test and two-hour comparison](research/performance-build119.md)

Game mode shortens long pauses in automatic 24 kHz Silero dialogue, including background speech. This happens as the player buffers each line. A quiet gap of at least 160 ms between words becomes 125 ms, or 95 ms if a reply that counts toward pacing is already waiting. An ending with at least 80 ms of quiet audio keeps 30 ms, including a 5 ms fade. The player preserves the beginning of the line. Movie mode, manual replay, objectives, voice previews and explicitly selected or imported tracks keep their original pauses. The saved audio stays intact. [Original playback comparison](research/performance-build120.md)

For a foreground line with a shortened ending, the player can start preparing the next buffer as soon as the last quiet samples have been rendered. This requires a waiting reply with a ready 24 kHz recording. The audio engine stays running so the output can finish playing the previous word. The reader rechecks the queue, voice and recording at the transition. A late reply may arrive after the player has already scheduled the ending. [Measured transitions and limits](research/performance-build122.md)

The local system log shows separate timings for capture, queue wait, the first PCM buffer and scheduling it for playback. It records an occurrence ID, the voice and the actual source of the audio. The values are `library` for an explicitly selected recording, `cache` for a matching generated file, `prepared` for a reply prepared during the preceding line and `synthesis` for newly generated speech. The last timestamp records buffer scheduling. The audio device adds its own delay. [Four-excerpt timing comparison](research/performance-build123.md#main-comparison)

```sh
log stream --info --predicate 'subsystem == "local.subtitlesreader.reader" AND category == "SpeechTiming"'
```

During development, a standalone replay of one crowded GTA VI scene reached audio scheduling for a foreground line in **0.55 s** with priority enabled and **3.83 s** with priority disabled. Both runs used warm VoiceDesign at 1.25×. The priority run skipped one waiting crowd line. These timings start when a subtitle has been confirmed and end when the first buffer is scheduled. [Warm synthesis results for all built-in voices](../CHANGELOG.md#voice-latency)

The Remote Play tests also measure time from the first visible subtitle to OCR confirmation and playback. The window-capture test runs recognition and synthesis together on a timed replay of GTA dialogue. [OCR quality and timing](remote-play-ocr.md) · [Queue and playback timing](remote-play-audio.md)
