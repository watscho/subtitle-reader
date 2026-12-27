# Changelog

## [1.7.9](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.9) · 2026-12-27

Build 135 · [Download for Apple silicon](https://github.com/watscho/subtitle-reader/releases/download/v1.7.9/Subtitle-Reader.dmg) · [Installer checksum and test results](docs/progress.md#verification-results)

- Three more Russian voice packs with a female and a male voice each: XTTS-v2, F5-TTS Russian and ESpeech. Listen to the samples and read a short description of each pack before downloading. XTTS-v2 starts speaking in about 0.2 seconds and suits live dialogue. F5-TTS and ESpeech need a few seconds per phrase and suit recording lines in advance. XTTS-v2 and F5-TTS Russian are for non-commercial use only. [Measurements](docs/research/gta-voices-dec15.md#app-integration-in-build-134)

- Downloads for these packs continue from the same point after a dropped connection. Existing recordings and installed packs stay in place.

## [1.7.8](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.8) · 2026-12-25

Build 133 · [Download for Apple silicon](https://github.com/watscho/subtitle-reader/releases/download/v1.7.8/Subtitle-Reader.dmg) · [Installer checksum and test results](docs/progress.md#verification-results)

- Fixed a crash that could close the reader after the game window was moved, resized or selected again. It happened when the selected area had a width 1 to 7 pixels above a multiple of 64, about one width in nine. Versions 1.7.6 and 1.7.7 are affected.

- Game mode speeds up speech less often. The current line gets faster only when the next reply would start more than 1.25 seconds after its subtitle, and only as much as that reply needs. In a replay of 313 lines from a live session, the share of lines played above 1.3× fell from 24% to 11%, with the same number of expired replies. In dense exchanges a reply can start later: the 90th percentile of the wait rose from 1.04 to 1.68 seconds. [Measurements](docs/research/dialogue-pace-dec25.md)

- In a Russian dialogue, shop signs and misread text in Latin letters no longer go to the English voice and hold up the replies behind them. Russian lines with foreign words, and exclamations such as «А-а-а!» read in Latin letters, now use the Russian voice.

- TeraTTSv2 stays loaded while dialogue continues, even when saved recordings cover a minute of it. A new line no longer waits more than four seconds for the voice to load again.

## [1.7.7](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.7) · 2026-12-25

Build 131 · [Download for Apple silicon](https://github.com/watscho/subtitle-reader/releases/download/v1.7.7/Subtitle-Reader.dmg) · [Installer checksum and test results](docs/progress.md#verification-results)

- A line heard in several scenes can have a separate recording for each of them. The reader follows the current scene by the text of the preceding subtitles and plays the matching recording. The line's panel lists them under **Scene recordings**. [How it works](docs/dialogue-library.md#recordings-for-scenes)

- **Ready-made profiles** now offers two Russian dubs of GTA VI. **Profile 1** updates the previous one: for 3,012 repeated lines it plays the recording made for the current scene. **Profile 2 (new)** has 350,493 recordings, mostly from a third-party AI dub. Each installs as a separate profile and leaves earlier copies as they are. [Sizes and free space](README.md#move-a-voiced-profile-to-another-mac)

- Importing or exporting a large profile no longer fills memory. In a test with 15,000 files the peak while copying recordings fell from 409 to 15 MB, and the peak after writing and unpacking the profile file fell from 937 to 67 MB.

## [1.7.6](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.6) · 2026-12-25

Build 127 · [Download for Apple silicon](https://github.com/watscho/subtitle-reader/releases/download/v1.7.6/Subtitle-Reader.dmg) · [Installer checksum and test results](docs/progress.md#verification-results)

- Speech starts sooner after a subtitle appears. In live window tests with warm Silero, the median from the first visible frame to the first sound fell from 329 to 191 ms for separate lines and from 775 to 539 ms in fast exchanges. New text is read on its first frame, and playback no longer loses 75–85 ms at the start of each line. [Measurements and limits](docs/research/subtitle-to-sound-dec25.md)

- Fixed a visible line of Mandy's being spoken twice when recognition switched between «Мэнди» and «Манди», and a short last word being separated from its subtitle. A line that the game types letter by letter is read once it is complete.

- If the audio output changes during a line, the line continues on the new device.

- TeraTTSv2 now warms at game start even during a memory warning. Its four voices share one worker for 30 seconds of idle time during a warning and 60 seconds normally. Stop releases the worker immediately.

- Every Game mode profile can match subtitle speakers against a second window region. Reopening the saved window restores both regions and the **Use speaker name** checkbox.

## [1.7.5](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.5) · 2026-12-15

Build 126 · [Download for Apple silicon](https://github.com/watscho/subtitle-reader/releases/download/v1.7.5/Subtitle-Reader.dmg) · [Installer checksum and test results](docs/progress.md#verification-results)

- Added four Russian TeraTTSv2 voices with offline previews and automatic word stress. The installed pack appears first. New profiles use Female 1 for Russian subtitles, and Auto prefers TeraTTSv2 for Russian characters. Existing voice selections are preserved.
- Successful source builds replace `build/` with the fresh app alone (`./build.sh`) or the app and installer (`./package.sh`). Keep personal files outside this directory.

## [1.7.4](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.4) · 2026-12-15

Build 124 · [Download for Apple silicon](https://github.com/watscho/subtitle-reader/releases/download/v1.7.4/Subtitle-Reader.dmg) · [Installer checksum and test results](docs/progress.md#verification-results)

### Recognition and recovery

- Keep up to two subtitle crops when PS Remote Play OCR falls behind. In Game mode, double-check a clear, brief caption on the same frame even after consecutive slow reads. When a new reply appears below a line already read, speak only the new text.
- Restart a stalled, warmed OCR helper sooner. Detect a suspended helper during startup while still allowing macOS time to compile its recognition model.
- Prepare recognition while the dialogue catalogue loads. Reuse an idle preview helper when redrawing a selection or starting capture in Game mode or with PS Remote Play OCR enabled. Remote Play can start on the first live frame when no preparation is in progress.
- Ignore controller buttons and adjacent menu labels in Game mode. Avoid repeating a visible line after a brief recognition gap or a change between «Кэл» and «Кол». Read the Latin lookalike `Bce!` as «Все!» in Russian dialogue.

### Dialogue and playback

- Let an idle Silero voice prepare the next confirmed foreground reply while the current line plays. Check the speaker and voice again before playback.
- Shorten long pauses and quiet endings in automatic Game-mode Silero dialogue. Start a prepared reply sooner while keeping the beginning of each line and the original recordings intact.
- Adjust playback speed sooner when a reply risks waiting a second or longer. The current line finishes and the 2× limit stays in place.
- Release temporary audio buffers as speech arrives. During a memory warning, keep an active Silero voice available for up to five seconds after the line ends. Stop and critical memory pressure cancel this grace period.

[Vision recovery and brief subtitles](docs/research/performance-build123.md) · [Silero transitions](docs/research/performance-build122.md) · [Long waits](docs/research/performance-build121.md) · [Pause handling](docs/research/performance-build120.md) · [Sustained playback and memory](docs/research/performance-build119.md) · [Preparing the next reply](docs/research/performance-build118.md) · [OCR startup](docs/research/performance-build117.md) · [Initial gameplay comparison](docs/research/performance-build114.md)

## [1.7.3](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.3) · 2026-12-13

### Dialogue and playback

- Keep more replies in fast Game-mode exchanges. The reader estimates when each queued line can start using the remaining recording length and the replies ahead of it. When several replies risk starting late, playback at the default 1.12× can briefly reach 1.96×. The current line finishes and the 2× limit stays in place.
- With cast priority on, background voices waiting in the queue no longer speed up a foreground line on their own.
- Warm the selected Silero voices while choosing a capture source. Check that the requested voices are ready and keep them warm during active dialogue, including playback from saved recordings.
- Start playing a matching recording while cleanup of a large audio folder runs in the background.
- Limit the playback history kept for duplicate detection and reduce the work needed to advance a long Movie-mode queue.

### Recognition

- Reduce repeated OCR work on stable game captions with a speaker name. Check for new text and speaker changes across the entire selected area.
- Read the first frame after a pause immediately. Limit extra Remote Play OCR passes to the time available before the next sample.
- Retry a failed Vision request once when the frame is still needed. Recover sooner if the OCR helper cannot read its first frame.
- Avoid repeating a visible line when OCR misreads a Spanish language cue or drops the second row of a wrapped caption. Find saved recordings even if OCR misses one dot in an ellipsis.
- Improve recognition of GTA VI speaker names, including Billy, Buck Wilder, Lucia and quoted group names such as Last Chapter.
- Keep the race-car objective and gameplay prompts, including Russian rifle prompts, out of spoken dialogue.

[Gameplay replay and performance measurements](docs/research/performance-build112.md) · [Updated English screenshots](README.md#screenshots)

## [1.7.2](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.2) · 2026-12-06

- Reuse the OCR helper’s input buffer so it can read changing game frames with fewer allocations and copies.
- Reclaim unused VoxCPM2 buffers after brief pauses while keeping the model ready for the next line.
- Warm VoxCPM2 ahead of game dialogue when the selected profile can use it. Recent dialogue keeps the worker ready within its idle timeout.
- Skip automatic Game-mode dialogue still waiting three seconds after recognition. Reserve time for successive cast replies, keep skipped text in history and finish the current line normally.
- Keep cropped and repeated OCR readings of a visible subtitle out of game narration. Start warming Silero when capture is requested.
- Add a per-profile library-only mode for automatic playback of saved audio.
- Keep the subtitle and speaker regions aligned when the window preview changes shape and show the appropriate selection, move and resize cursors.
- Correct Lucia's speaker label in the existing GTA VI history entry when OCR changes `Лусил` to `Лусия` on the same visible subtitle. The saved line plays once.
- Recognize the clipped GTA VI speaker label `усия:` as Lucia so the same subtitle stays in one history entry and plays once.
- Compare nearby OCR readings using bounded edit distance to reduce subtitle matching work while retaining the same acceptance thresholds.

## [1.7.1](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.1) · 2026-12-05

- Show live download progress for ready-made profiles. Pause and resume from saved bytes after closing the app or losing the connection. Cancel to remove the partial download.

## [1.7.0](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.0) · 2026-12-05

- Download and install the GTA VI Russian dubbing profile from **Characters → Ready-made profiles**. The app verifies the 3.19 GB download and adds a separate game profile with 119,627 recordings.
- Import and play compact game profiles with AAC recordings. Saved clips decode on demand, and existing PCM profiles still play.
- Apple Vision now uses the configured English and Russian language list directly to avoid recognition stalls on overlapping subtitles. Both languages remain available offline.
- Game capture keeps the current orientation when it recognizes a speaker label and filters controller prompts above dialogue. Remote Play can recover a brief two-line caption when the same lower line surrounds one complete reading. A clipped first row with one extra letter no longer triggers a repeat of a long wrapped line.

## [1.6.0](https://github.com/watscho/subtitle-reader/releases/tag/v1.6.0) · 2026-12-04

### Share game profiles

- Export a single `.srpack` file with characters and recorded lines. The full text catalogue, recognition history and screen settings are optional. The file includes the profile name and reading settings. Voice models are installed separately.
- Open a profile from Finder or **Transfer → Import from file…**. Choose which parts to import into a new or existing profile. Older `.srprofile` packages and JSON files still work.
- Compare local and incoming audio when language and text match. Keep either version per line or apply one choice to all matches. Local recordings are kept by default. Fixed playback when different recordings share a filename.
- **Ready-made profiles** shows a preview of the planned catalogue. Downloads are not available yet. The GTA VI library still accepts local ZIP files, folders and TSV files.

### Choose voices and manage recordings

- Listen to all 23 offline samples across six packs before installation. Select voices by language and change them later with the settings gear. Silero downloads only the selected language models.
- Installed packs appear first. Each pack shows its model size and a help button explaining where it works best. Help buttons use the same information icon as Reading mode.
- Switch between **EN** and **RU** to see the enabled voices for that language in subtitle and character menus. New profiles prefer VoxCPM2 Female for Russian and Male for English, with VoxCPM2 speed at 1.15× and main volume at 130%. Saved settings remain intact.
- Play, import, replace and delete recordings while reading. **Replace…** can replace a generated take with your own file.

### Recognition and reliability

- If macOS text recognition stops responding, the reader restarts the OCR helper and resumes the current capture and speech queue. The session and selected region stay in place.
- Game mode filters partial licence plates before they reach history or speech. Plate numbers within spoken dialogue are preserved.

## [1.5.3](https://github.com/watscho/subtitle-reader/releases/tag/v1.5.3) · 2026-12-03

- Import a WAV, AIFF, MP3 or M4A recording for a line in the catalogue or session history. The reader plays it when the complete line appears. Export any saved take as a WAV.
- Preview a line with its selected voice and delivery before creating or replacing a recording. A fixed status row shows when the model loads and when speech generation begins. Capture instructions stay visible in the main window.
- Filter session history by character or unknown speaker. Search, audio filters and bulk selection work together across pages. Shaded panels mark the scrolling lists in both library tabs.
- Use one **Import subtitles…** button for individual TSV files and, in the GTA VI profile, bilingual ZIPs or extracted folders.
- Redrawing or dismissing the capture region cancels its pending OCR preview. Text from the previous selection can no longer replace the current preview.

## [1.5.2](https://github.com/watscho/subtitle-reader/releases/tag/v1.5.2) · 2026-12-03

- VoxCPM2 and Fish S2 Pro retain a smaller pool of unused MLX buffers during speech. Voice engines start on demand and unload after 60 seconds without generation. Stop releases unused engines immediately. If macOS remains critically low on memory, the reader skips unfinished live speech, continues to play saved recordings and waits for recovery before generating more. Existing recording keys and profile assignments are unchanged. [Memory fixes and measurements](docs/research/voice-memory-postmortem.md)

- The character roster’s **Actions** menu can set playback or voice, approve names, or ignore all checked characters in one operation. Each group action asks for confirmation and shows the selected character count.

- Character cards show the selection checkbox, name and gender on the top row with shorter Merge, Approve and Ignore actions. Playback and voice follow below. The dialogue counts now appear at the bottom of each card.

- Profile settings can delete the selected game profile after confirmation. Its dialogue files move to the Trash and the reader switches to a remaining profile.

- Character names follow the roster language, including Russian spellings for Dimez and Tip Dollaz. Reset, delete and TSV sync in the character window now affect only the current language. Original subtitle names, voice assignments and history links remain intact.

- Added a help button beside **Prioritize character dialogue** to explain the Game mode queue and what changes when priority is on or off.

- Shortened the English macOS voice menus to Samantha, Daniel and Tessa where available. Existing selections keep working, including voices outside the shortlist.

- Installed Russian and English macOS voices are available for live reading, characters, previews and saved recordings without a separate voice pack. Existing voice selections are preserved.
- Successful source builds replace `build/` with the fresh app alone (`./build.sh`) or the app and installer (`./package.sh`). Keep personal files outside this directory.

- Profile settings now use Jason in the speaker-format examples and subtitle preview in both interface languages.

- VoiceDesign and VoxCPM2 now use **Auto** by default when no delivery instruction was saved. Existing presets and custom prompts take precedence. **No instruction** explicitly opts out. The editor shows the inferred preset and its English prompt. Choose a preset or edit the prompt to override it.

- VoiceDesign and VoxCPM2 have ten delivery presets in the voice and track editors. Selecting a localized name fills the direction field with an editable English prompt.

- The sliders beside a character now save pitch, speed, volume and delivery for that character and voice in the current game. The main window and **Default voices** keep shared settings. Choose **Use profile settings** on a character to restore inheritance.
- The **¡** buttons explain which voice or recording you are editing and how to write delivery instructions for VoiceDesign and VoxCPM2.
- The character window groups Name, Gender, Voice and Playback in one row, with search and the three roster actions below. Group playback controls sit on their own row on New and Approved. A labeled group box now separates the scrolling character list from the fixed controls.
- Russian and English voice controls in the reader window share the same native group box style as the default character voices.

## [1.5.1](https://github.com/watscho/subtitle-reader/releases/tag/v1.5.1) · 2026-12-03

### Dialogue recordings

- The catalogue and session history show which subtitles have recordings. Select a line to play a take, generate the first one from its final text, change its voice or model, or delete its audio.
- Filter either view by **All**, **With audio** or **Without audio**. **Select all** covers every page of the current search, character filter or session. Record missing lines in one batch. For existing audio, review the distinct takes and select which ones to regenerate or delete. Completed recordings survive cancellation.
- Each game saves the **Without audio** model as soon as you select it. Both views restore that choice after a restart. **Auto** uses the profile’s voices. If the chosen model lacks a voice for a selected language, the reader identifies the language before recording.
- Open **Voice settings** beside a voice to preview your own line and adjust pitch, speed and volume. VoiceDesign and VoxCPM2 also accept delivery instructions. A saved recording can have its own tuning.

### Profiles and installation

- The built-in GTA VI profile links to the community subtitle source in **Characters… → Dialogue library**. **Import Russian and English…** reads both TSVs from one downloaded ZIP or extracted folder and imports the speaker directory when available. New installations start with an empty dialogue library. Gameplay history and recordings are stored locally.
- **Delete all names…** clears the three character lists for the active game. The library can also delete one catalogue line, the whole catalogue, selected session entries or a session, with confirmation.
- The installer requires **macOS 15.0 or later on Apple silicon (arm64)**. The English and Russian **About Subtitle Reader** window and the installation guide list capture permission, voice setup and disk space. [Minimum system requirements](README.md#minimum-system-requirements)

## [1.5.0 source tag](https://github.com/watscho/subtitle-reader/tree/v1.5.0) · 2026-12-02

Build 46 was tagged for source. The changes below are included in the 1.5.1 installer.

### Game profiles and playback

- **Reset settings** keeps names and approvals in the active game. Voices and playback return to Auto, and the profile infers gender again. **Sync with TSV** can populate cards from a local speaker directory and link subtitles using verified Explorer IDs and unambiguous signed history.
- The **Name** filter lists characters across all status tabs for the selected game and language. Choosing a name opens its tab and clears the other filters.
- Character voice menus follow the character's known gender. Auto prefers the matching VoiceDesign voice when installed and uses the profile's chosen default when set.
- Game profiles now collect on-screen dialogue in a searchable local library. Import a UTF-8 TSV with a column preview, review original OCR beside the corrected text, and assign selected history entries to a character. A shared phrase can belong to several characters with separate appearance counts.
- Finished voice lines are cached per game and can play again across sessions. **Prepare character’s lines** renders the selected character’s catalogue on demand with progress and cancellation. Live speech has priority over preparation.
- Full profile exports now include dialogue, session history and generated audio in a Finder `.srprofile` package. Existing character packs and legacy JSON profiles can still be imported.

- Select several visible names in **Characters…** and set them to **Auto**, **Foreground**, **Background**, or **Muted** together. Each character keeps their assigned voice. The window opens taller, can be resized, and explains the playback choices beside the selection menu.
- Choose the optional **Use L2 name** area beside **Start reading** in the GTA VI window preview. Enable it and adjust the suggested region. A matching speaker uses the main volume for that line, even if the prompt disappears before playback. Other passersby on Auto use the background mix. Muted characters stay silent. A new window selection starts with the option off, and **Start** reuses the saved choice.
- Saved PS Remote Play capture prefers the visible game window when hidden windows share its title. Switching profiles can reopen source selection from the Characters window.
- **Prioritize character dialogue** estimates how much queued speech is ahead of GTA cast or explicitly foreground characters. When the queue falls behind, it can skip older waiting lines. The current line finishes, and mission objectives keep their place.

### Recognition and voices

- A single TSV text can correct a comma read as a period or a period read as a comma when the full subtitle matches in the same language. An exact match takes priority. Competing punctuation variants keep the OCR text.
- **PS Remote Play OCR** samples the selected window at 8 Hz while reading. On a five-line replay, every line reached the player in both trials at each rate. Median latency to the first audio buffer was 427–433 ms at 8 Hz and 516–665 ms at 5 Hz. [Capture timings](docs/remote-play-audio.md#window-capture-with-speech-at-5-and-8-hz)
- A visible multiline subtitle stays recognized when OCR temporarily loses an interior row. Restoring that row no longer queues a duplicate ahead of the next reply.
- The Russian female VoxCPM2 voice uses a Russian prompt for warm, clearly articulated conversation. At matched playback levels, local transcription matched 18 of 23 complete phrases, up from 13. [Voice comparison](docs/npc-dialogue-audio.md#the-tourists-diction-in-build-38)

### Verification

- Recorded GTA replays covered name matching, duplicate suppression, queue delay, and speech levels. The final queue replay played all five Lucia lines. The first buffer for the delayed reply reached the player after 2.60 s with the saved regions. Three queued tourist lines were skipped. [Replay setup and results](docs/npc-dialogue-audio.md)
- [Local checks and reproduction notes](docs/README.md#build-and-test)

## [1.4.0](https://github.com/watscho/subtitle-reader/tree/v1.4.0) · 2026-12-02

### Game profiles and characters

- Each game profile saves its capture source and region, reading mode, voices, speeds, volume, character settings, and OCR options. Switching profiles during reading resumes from the saved source when it matches.
- **Characters… → Transfer** exports character packs and full profiles as JSON. Character packs merge into the selected profile and prompt for conflicting aliases. Full profiles import as separate copies.
- Added nine starter characters for GTA VI in Russian and English. Installations with existing profiles keep their saved character decisions and voice assignments. Search finds aliases, and the roster filters by status, gender, voice assignment, and playback.
- Choose from three speaker formats or use a custom regular expression. **Characters… → Settings** previews the name and spoken text before saving.
- **Ignore name** routes subtitles with an incorrect speaker label to the regular reader voice. **Restore name** moves the entry back to **New**. Choose **Muted** in the character’s playback menu to skip their lines.

### Remote Play and startup

- Added optional **PS Remote Play OCR** per profile. The reader checks frame quality and recent subtitle history before trying a second recognition pass on difficult crops. [OCR comparison and methodology](docs/remote-play-ocr.md)
- In Game mode, the reader prepares recognition and the selected voice backends on launch. **Warming up…** changes to **Ready** after preparation. Pressing **Start** during warm-up waits for preparation before capturing.
- In two cold-start window replays of one seven-line GTA VI scene, all seven lines reached playback after both an early start and a start after **Ready**. After **Ready**, capture began about 0.13 seconds after clicking **Start** in the test. [Startup and playback measurements](docs/remote-play-audio.md)

### Interface

- Moved profile management and transfer into **Characters…**. The English and Russian selectors in both windows stay in sync.
- Aligned the voice and playback menus and the speaker-format fields. Added reading-mode help on hover and click.
- Added individual reset buttons for speed, volume, and background volume. Volume resets to 100%, background volume to 25%, and speed to the default for the current voice and reading mode.

## [1.3.0](https://github.com/watscho/subtitle-reader/tree/v1.3.0) · 2026-12-01

### Characters and dialogue

- Added character profiles in Game mode. The reader discovers speaker names locally and lets you approve a name, block an incorrect label, or pick a voice for an individual character. Set separate male and female defaults for Russian and English. Ambiguous names use the regular voice until assigned.
- Added **Merge with…** for duplicate OCR names. The selected character keeps their name and settings. The reader recognizes the saved spellings as one speaker, even if OCR switches between them mid-subtitle.
- Added automatic, foreground, background, and muted playback per character. Known GTA VI crowd roles start in the background. The background mix softens treble and defaults to 25% of the main voice level.
- The background slider updates during playback. At **0%**, new background lines are left out of the speech queue, waiting background lines are cleared, and any background line already playing stops.
- **Prioritize character dialogue** is on by default for GTA VI. When the queue falls behind, waiting foreground dialogue takes precedence over crowd lines. Manual settings are remembered.

### Recognition and playback

- Recover more lines when game dialogue wraps or overlaps. The reader keeps the speaker for wrapped text, reads newly exposed continuations, and tracks highlighted objectives separately as the highlight fades.
- Suppress repeats caused by a clipped line, a briefly missing label, or known spelling variations. Preserve actual replies with identical words and repeats after the original subtitle has cleared.
- Skip subtitle language cues such as bracketed “In Spanish” during synthesis, including common OCR variations. Correct misread digits in the Russian “Э-э-э…” hesitation.
- Keep a recently used character voice model warm between turns. Added local timings for capture, queue wait, first PCM, and playback scheduling. [Game mode guide](docs/game-mode.md)

### Voice latency

Warm synthesis on an Apple M5 Pro with 48 GB of memory and macOS 27.2.1. Each of the 23 built-in voices ran the same three phrases for its language ten times, for 690 timed requests. Workers and each voice were warmed up first. Times run from sending text to receiving the first PCM buffer. Capture, OCR, queue wait, and playback are outside this measurement.

P90 is the 27th fastest of 30 measurements. Both releases use the same test phrases and default worker settings. Timings vary with the text and system load. Imported Piper voices depend on the selected model.

| Language | Voice | 1.3.0 median (ms) | 1.3.0 P90 (ms) | 1.2.0 median (ms) | 1.2.0 P90 (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| Russian | VoiceDesign 1.7B · Female | 108 | 170 | 87 | 151 |
| Russian | VoiceDesign 1.7B · Male | 103 | 203 | 85 | 152 |
| Russian | VoxCPM2 · Female | 992 | 1403 | 644 | 1205 |
| Russian | VoxCPM2 · Male | 592 | 931 | 525 | 1122 |
| Russian | Fish S2 Pro · Female | 765 | 1292 | 682 | 784 |
| Russian | Fish S2 Pro · Male | 725 | 1126 | 692 | 764 |
| Russian | Silero · Female 1 | 22 | 24 | 20 | 22 |
| Russian | Silero · Female 2 | 21 | 22 | 20 | 21 |
| Russian | Silero · Male 1 | 21 | 23 | 19 | 21 |
| Russian | Silero · Male 2 | 19 | 21 | 19 | 19 |
| Russian | Qwen · Female | 162 | 181 | 147 | 163 |
| English | VoiceDesign 1.7B · Female | 90 | 128 | 83 | 86 |
| English | VoiceDesign 1.7B · Male | 93 | 119 | 84 | 85 |
| English | VoxCPM2 · Female | 989 | 1285 | 829 | 1830 |
| English | VoxCPM2 · Male | 1392 | 1879 | 1087 | 1938 |
| English | Fish S2 Pro · Female | 756 | 1490 | 681 | 820 |
| English | Fish S2 Pro · Male | 696 | 1632 | 693 | 770 |
| English | Silero · Female 1 | 30 | 51 | 25 | 43 |
| English | Silero · Male 1 | 34 | 66 | 27 | 54 |
| English | Silero · Female 2 | 30 | 39 | 25 | 36 |
| English | Silero · Male 2 | 31 | 50 | 27 | 49 |
| English | Kokoro · Female 1 | 224 | 242 | 227 | 240 |
| English | Kokoro · Female 2 | 251 | 275 | 255 | 270 |

The original CSV files for versions 1.1.0–1.3.0 are no longer available on GitHub. The tables here preserve the per-voice results. [Test phrases](#voice-latency-2)

## [1.2.0](https://github.com/watscho/subtitle-reader/tree/v1.2.0) · 2026-12-01

- Expanded **VoiceDesign 1.7B** to four voices. Choose a female or male voice in either Russian or English.
- Added **VoxCPM2** and **Fish Audio S2 Pro** as downloadable offline packs. Each adds two Russian and two English voices.
- Improved Qwen and VoiceDesign delivery, including shorter pauses in Game mode, Russian pronunciation fixes, and delivery cues from nearby dialogue for Russian VoiceDesign.
- Added separate playback speed settings for Qwen and VoiceDesign in Game mode, VoxCPM2, and Fish S2 Pro. The defaults are 1.25×, 1.15× relative to the tuned VoxCPM2 tempo, and 1.00×, respectively.
- Standardized voice menu labels across packs with the model, voice type, and language.
- Added a download percentage and progress bar for model files. The app reconnects to an active installation after being reopened.

### Voice latency

Warm synthesis on an Apple M5 Pro with 48 GB of memory and macOS 27.2.1. Each of the 23 built-in voices ran the same three phrases for its language ten times, for 690 timed requests. Workers were warmed up first. Times run from sending text to receiving the first PCM audio, with standard delivery settings and no preceding dialogue. Screen capture, OCR, queue wait, and playback are outside the measurement.

P90 is the 27th fastest of 30 measurements. The last column shows published 1.1.0 medians where the voice existed in that release. A dash means the voice is new in 1.2.0.

| Language | Voice | 1.2.0 median (ms) | 1.2.0 P90 (ms) | 1.1.0 median (ms) |
| --- | --- | ---: | ---: | ---: |
| Russian | VoiceDesign 1.7B · Female | 87 | 151 | 89 |
| Russian | VoiceDesign 1.7B · Male | 85 | 152 | — |
| Russian | VoxCPM2 · Female | 644 | 1205 | — |
| Russian | VoxCPM2 · Male | 525 | 1122 | — |
| Russian | Fish S2 Pro · Female | 682 | 784 | — |
| Russian | Fish S2 Pro · Male | 692 | 764 | — |
| Russian | Silero · Female 1 | 20 | 22 | 21 |
| Russian | Silero · Female 2 | 20 | 21 | 21 |
| Russian | Silero · Male 1 | 19 | 21 | 20 |
| Russian | Silero · Male 2 | 19 | 19 | 19 |
| Russian | Qwen · Female | 147 | 163 | 145 |
| English | VoiceDesign 1.7B · Female | 83 | 86 | — |
| English | VoiceDesign 1.7B · Male | 84 | 85 | — |
| English | VoxCPM2 · Female | 829 | 1830 | — |
| English | VoxCPM2 · Male | 1087 | 1938 | — |
| English | Fish S2 Pro · Female | 681 | 820 | — |
| English | Fish S2 Pro · Male | 693 | 770 | — |
| English | Silero · Female 1 | 25 | 43 | 26 |
| English | Silero · Male 1 | 27 | 54 | 28 |
| English | Silero · Female 2 | 25 | 36 | 25 |
| English | Silero · Male 2 | 27 | 49 | 28 |
| English | Kokoro · Female 1 | 227 | 240 | 223 |
| English | Kokoro · Female 2 | 255 | 270 | 242 |

The benchmark uses the [same phrases as 1.1.0](#voice-latency-2). Imported Piper voices depend on the model you select.

## [1.1.0](https://github.com/watscho/subtitle-reader/tree/v1.1.0) · 2026-12-01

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

The results cover the voices available in Subtitle Reader's downloadable packs. Imported Piper voices depend on the model you select.

## [1.0.2](https://github.com/watscho/subtitle-reader/tree/v1.0.2) · 2026-11-30

- Added **Game** and **Movie** modes. You can switch while reading, and the app remembers your choice.
- **Game** finishes the current line and trims the oldest unread dialogue when it falls three seconds behind. Longer backlogs lose more lines. After two seconds without visible dialogue, the mode keeps the last waiting line. Highlighted objectives and manual repeats stay queued.
- **Movie** reads every recognized line in order, including after the scene ends.
- Automatic speed responds faster in both modes. With a backlog, playback can reach 50% above the selected rate, up to 2×, and the main window shows the current speed during the boost.
- Highlighted objectives are queued separately from dialogue. Two rows of dialogue can still be read together as a single subtitle.
- Documented how to improve recognition when PS Remote Play looks blurry or heavily compressed. See [Subtitles in PS Remote Play](README.md#subtitles-in-ps-remote-play).

## [1.0.1](https://github.com/watscho/subtitle-reader/tree/v1.0.1) · 2026-11-29

- Highlighted game objectives are read once while active, including when they briefly disappear or dialogue changes above them.
- Subtitle rows are confirmed independently across fresh frames. Small OCR changes and clipped words are less likely to cause repeated readings.
- Improved recognition of low-contrast text in compressed streams.
- Added more confirmation before switching between English and Russian, reducing unintended language switches.
- Made mirrored-text detection more stable when recognition quality drops for a frame.
- Documented how to update the app while keeping saved settings, capture regions, and voice packs.

## [1.0.0](https://github.com/watscho/subtitle-reader/tree/v1.0.0) · 2026-11-28

- First public release for Apple Silicon Macs running macOS 15 or later. Reads on-screen English and Russian subtitles aloud using local recognition and speech synthesis.
- Added automatic language detection, separate English and Russian voice selection, and a bilingual interface.
- Added a 2.4 MB installer and in-app downloads for Silero, Kokoro, and Qwen voice packs. Voice packs work offline after setup.
- Added importing of Piper voices from an ONNX model and its matching JSON file.
- Added a two-line preview, saved capture regions, mirrored-text correction, and filters for signs and license plates.
- Added voice samples, speed and volume controls, adaptive playback, and a shortcut to replay the last completed subtitle.
- Published the source under the MIT License and included third-party licensing notices.
