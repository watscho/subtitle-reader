# Game profile dialogue library

Open **Characters…**, select the game and choose **Dialogue library**. The catalogue shows each phrase, its language, the characters who say it and how often each one said it. Several characters can share a phrase. Session history records each appearance separately.

![How a captured subtitle reaches session history, character cards and audio playback](assets/dialogue-library.svg)

## Import and preparation

For the GTA VI Russian dub, choose **Characters… → Ready-made profiles → Download and install**. If you have a [prepared profile](#transfer), open the `.srpack` file. To import local subtitle files, choose **Import subtitles…** and select a ZIP or its extracted folder. The same button opens the column-mapping preview for individual TSV files.

1. Choose **Import subtitles…** and open a local UTF-8 file with headers. In the preview, select the text column and either set the language for the whole file or select a language column. Map the row ID, speaker and category when available. If the file also contains menus or character names, select the categories that hold dialogue.
2. If Russian and English share a row, import the file once per language with the corresponding text column. Reuse the source name when updating an import. A speaker in the TSV links the line to that character at import time. You can assign unsigned lines from the catalogue.
3. Open a character card, check its voice and choose **Prepare character’s lines**. You can close the library during preparation. Switching games stops it. The app also caches completed speech during play. Sessions in the same profile share audio, with separate recordings for different voices, languages and synthesis settings. The current speed and volume apply at playback.
4. In **Session history**, choose a session. Select a corrected line to see the original OCR. You can assign one speaker to one or more selected entries. Suggested speakers for unsigned lines require confirmation. Appearance counts track lines actually shown on screen.

When a subtitle gains a second row, the reader extends the existing history entry and speaks the new fragment. Capture records confirmed dialogue before checking background volume, voice availability or the playback queue. The replay shortcut uses the same audio.

In **Characters…**, **Reset settings…** restores Auto for voice and playback in the current interface language. The profile infers gender from the name again and keeps names, statuses, history and cached audio. **Sync with TSV** populates cards from the active language in the profile's speaker directory and links lines using verified Explorer IDs and text or unambiguous session evidence. Each automatic link shows its source. A full profile export includes the speaker directory. Importing revised text removes outdated links.

## Voice settings

The sliders in the reader window and under **Default voices** edit the selected voice for the current game. The sliders beside a character edit that voice for that character only, including when the character uses **Auto**. A character inherits the shared settings until you save different values. Open the character’s sliders, choose **Use profile settings**, then **Save** to follow shared changes again. Each voice retains its own settings if you switch away and back.

Use the **ⓘ** button beside the sliders to check their scope. Pitch, speed and volume affect playback. For VoiceDesign and VoxCPM2, **Voice direction** adds a written instruction to the synthesis prompt without translating it or changing the subtitle language. Try a short English phrase such as “Firm and urgent, with clear diction.” You can also try Russian. Leave the field blank to use the built-in delivery. Use **Play sample** in the voice editor to hear changes before saving.

Use the menu beside **Voice direction** in either the voice editor or the track editor to choose one of ten deliveries. The names follow the interface language. Selecting one replaces the field with an English instruction and keeps the subtitle text, pitch, speed and volume unchanged. For example, **Stern** inserts “Speak with quiet authority. Stress the key words and end each sentence firmly.” Edit the instruction freely, or clear it for the built-in delivery.

**Auto** is the default for all VoiceDesign and VoxCPM2 voices. It infers a delivery separately for each line and runs locally, using Russian and English words, phrases and punctuation. For example, “Hands up!” selects **Stern** and “I'm scared” selects **Frightened**. An unrecognized line uses **Calm**. The voice editor shows the result for the test phrase. The track editor shows it for the text being recorded. Picking a preset or typing in the instruction field switches to manual delivery at the current scope. To override a single line while the voice stays on Auto, edit and regenerate its track. Select **Auto** again to resume automatic selection.

Saved presets and custom instructions keep their exact text. Older settings with no written direction now use Auto, including voices with custom pitch, speed or volume. Older builds did not distinguish a cleared field from an untouched field. To use the model without an extra instruction, select **No instruction** and save. This choice survives a restart. Existing recordings are not regenerated.

Settings in the **Track settings** window belong to that recording. Changing a profile or character voice does not rewrite saved takes. Changing delivery instructions creates a separate natural audio cache entry when the line is synthesized again.


### Character window layout check

At a window width of 880 points, the build 58 Russian interface gave the selection count zero width and 128 points of height. The English count measured 37 × 48 points at the same width. Build 59 moved the roster actions onto a second row when the controls did not fit. Build 61 gives the window a fixed order. The first row contains Name, Gender, Voice and Playback. Search, Delete all names, Reset settings and Sync with TSV share the second row. Group playback controls have their own row on New and Approved. The **Character list** heading and group box mark the scroll area. Only the character rows move when scrolling. The native UI regression checks that the selection count is wider than 45 points and no taller than 20 points at widths of 700, 740, 800, 880 and 1,100 points in both interface languages.

## Cached recordings

The catalogue and session history use a shaded panel to mark the scrollable list of lines. Voice previews and recording show the model name while loading and generating speech.

In **Track settings**, choose **Preview** to hear the line with the voice, pitch, speed, volume and delivery shown in the editor. Preview leaves saved recordings intact. Stop reading or wait for any audio preparation to finish before previewing.

In **Session history**, the **Character** picker lists speakers from the selected session and includes **Unknown speaker** when there are unassigned lines. It combines with text search and the audio filter. **Select all** uses these filters across every page.

Matching recordings play from disk without loading a voice engine, including manually preferred takes. During automatic Game-mode playback, the reader can shorten quiet intervals in 24 kHz Silero audio. This leaves the saved file intact. Manual replay, explicitly chosen takes and imported tracks preserve the original pauses. [Playback details](game-mode.md#diagnose-playback-delay)

A memory warning can keep an active Silero worker available for up to five seconds after speaking. If macOS reports critical memory pressure, the reader pauses new recordings until memory recovers. Finished takes stay available while preparation is paused. [Memory pressure tests](research/performance-build119.md)

In **Catalogue** and **Session history**, open **Without audio** and select the lines to record. The **Model** menu sits beside **Record selected**. **Auto** uses the voice assigned by the game profile. Choosing a model saves it immediately in the current game profile. The catalogue and session history share this choice, including after you restart the app. Choose **Auto** in either view to return that game to its profile voices. New games and profiles from earlier builds start on **Auto**. If a saved model is unavailable for a selected language, the menu keeps the preference and shows which language needs a voice. Choose a compatible model or **Auto** to record the selection. The reader uses the assigned voice when it belongs to that model, otherwise it looks for a voice of the same gender in the subtitle language. For a line with a single identified speaker, the chosen voice uses that character’s tuning when available and otherwise inherits the profile settings.

In **Session history → With audio**, choose **Select all** to select matching entries on every page of the current session. **Regenerate tracks…** and **Delete tracks…** open a list of the distinct recordings used by those entries. Uncheck any takes you want to keep. To regenerate, choose an installed model and confirm. Each take keeps its subtitle language, pitch, speed and volume. A repeated appearance uses the same updated recording. Deleting a recording removes it everywhere the profile uses that take and keeps the subtitles and session entries.

In **Session history**, choose **Without audio → Select all → Record selected** to generate the missing recordings for the entire session. If you entered a search, **Select all** covers its matches on every page. The selection count includes rows on other pages. Use Command-click to adjust individual rows, Shift-click for a range, or **Clear selection** to start over.

Each distinct subtitle uses its language and the selected speaker’s profile settings. If several selected appearances share the same text and language, the first selected appearance in session order with a known speaker supplies the voice. An unknown speaker uses the language default. Finished lines move into **With audio**. You can cancel and run the action again on the remaining lines.

In **Session history**, each row shows **Audio** with a count, or **No audio**. Select one row to open its recordings alongside the final subtitle and original OCR. The first recording uses the final subtitle and starts with the selected speaker’s voice when available. You can change the model, voice and settings before generating. The catalogue and repeated appearances of the same text in the same language share their recordings. Deleting a track updates all of those appearances. Removing the line from the catalogue keeps its recordings accessible from surviving history entries.

In **Catalogue**, choose **All**, **With audio** or **Without audio**. To record every missing line for a character or search, choose **Without audio → Select all → Record selected**. The selection covers every page. With a character filter, shared lines use that character’s voice. With **All characters**, a line linked to one character uses their voice, and unsigned or shared lines use the profile default for the subtitle language. You can stop recording and resume by selecting the remaining lines. Generating audio does not create session history.

Select **With audio** in the catalogue to find lines with saved recordings. A waveform and count show how many tracks belong to a line. Select it to see the voice and play its saved audio. A track remains playable after its voice pack has been removed.

In **Catalogue → With audio**, choose a character or enter a search, then click **Select all**. This selects matching lines on every catalogue page, including imported lines with recordings that have never appeared in a session. Choose **Regenerate tracks…** to pick an installed model, or **Delete tracks…** to remove recordings. The review lists each take once and lets you uncheck individual takes before confirming. Deleting audio keeps the catalogue text, character links and session history.

To create the first recording, select a catalogue line and click **Generate audio…**. The editor opens with the full subtitle and offers installed voices for its language. Confirm with **Generate track**. The recording appears under the line immediately. Creating audio adds no event to session history.

In **Catalogue** or **Session history**, select a line and click **Import…** on a line without audio to attach a WAV, AIFF, MP3 or M4A recording. Subtitle Reader copies the audio into the current profile as mono 48 kHz PCM. You can move or delete the source file afterwards. The reader uses this recording for the full matching line in that language, even if you change voices. When OCR adds just the end of a line, it still reads only the new words. Muted characters stay muted.

During reading, you can play, stop, import, replace or delete a saved recording without stopping capture. Preview audio can overlap live speech. To change a recording, click **Replace…** and choose a file for the full line. If several generated takes are present, use the button for the take you want to replace. Each line supports one imported recording. Once it exists, **Replace…** changes that recording and keeps the other takes. If the new file cannot be decoded, the previous recording remains available. Bulk regeneration leaves imported files alone.

Click **Export WAV…** beside the play button of the take you want, choose a folder and save. The WAV contains the saved mono samples at their recorded sample rate. Playback-only pitch, volume and speed adjustments are not baked into it. Export works without the original source file or voice pack and does not change the profile.

**Regenerate…** opens the settings for one recording. Pick an installed model and voice for the subtitle language, then adjust pitch, speed, volume and, for VoiceDesign or VoxCPM2, delivery instructions. Confirm with **Regenerate track**. The old recording stays available until the new one is ready. **Delete track…** removes the selected recording and preserves the phrase and its history.

For older profiles, the app checks unlabelled PCM files against reproducible synthesis keys, starting with recorded history when you enable the filter. Matching uses the subtitle text and voice assets. Files whose original synthesis configuration cannot be reproduced stay on disk without a guessed label.

### Recordings for scenes

A short line such as “Давай!” can belong to several scenes and characters. When the row IDs in the subtitle file name a scene (`story/0567/4f2a90c1` is a line of `story/0567`), an imported profile can hold one recording of the line per scene next to the general one.

The reader works out the scene from subtitle text alone and stores no pictures. It looks up the scenes of each recognized line and compares them with those of up to 12 different lines from the last two minutes. Newer lines and lines found in fewer scenes count for more. The recording of the most likely scene plays, then that of the next one. The general recording plays when the preceding lines give no hint or none of the likely scenes has a recording. [Scene matching](../Sources/DialogueScene.swift)

The line's panel lists these takes under **Scene recordings** with the scene each belongs to. **Replace…** there changes that scene only. A file imported with the main button changes the general recording.

Scene recordings travel with a full profile and need no extra setup. Builds before 1.7.6 (128) reject a profile that contains them. A tool that prepares such a profile stores the recording in `cached_tracks` with a `route_key` of 32 zeros followed by the first 32 hexadecimal digits of the SHA-256 of the scene name.

**Check on saved history, December 25.** The replay used 9,140 Russian lines from 41 real sessions, 7,208 of them present in the subtitle file.

| Measurement | Result |
| --- | --- |
| Lines found in several scenes | 1,767 |
| Preceding lines point to at least one of their scenes | 1,570 (89%) |
| A scene recording plays with the prepared Russian profile | 1,220 (69%) |
| Lines from a single scene, tested among the scenes of a random shared line | a scene chosen for 96%, the right one in 92% of those |

The history does not record who spoke, so this measures the scene and not the voice. Two characters who say the same words in one scene still share a recording. [Playback check](../Tests/Integration/DialogueScenePlayback.swift)

## Deletion

- **Characters… → Delete all names…** clears all three tabs for the current interface language in the selected game. Earlier appearances retain their speaker labels. A character can return with automatic settings after another encounter or TSV sync.
- In **Catalogue**, select a phrase and choose **Delete line…**. In the general library, **Delete entire catalogue…** removes all phrases and TSV links in both languages, including lines outside the current filter. Session history stays accessible. Importing the source again or encountering a line in play can return it to the catalogue.
- In **Session history**, select one or more entries and choose **Delete selected…**. **Delete session…** removes every entry in the selected session. Catalogue text stays available.

## Transfer

Choose **Transfer → Export profile…**. The default `.srpack` file includes the profile name, reading settings, characters and recorded lines with their indexed audio files. The [ready-made GTA VI profile](dubbing-workflow.md#profile-distribution) keeps its compressed AAC recordings on disk. The entire text catalogue, OCR history and screen settings are opt-in. **Select all** creates a complete backup including the speaker directory when present and legacy audio. The exporter filters a private SQLite snapshot, removes character examples and preceding dialogue when history is off, then rebuilds the database to discard deleted content. Excluding screen settings removes the capture source, regions and Remote Play flag. The reader checks the SHA-256 digest before previewing the contents. Open the file from Finder or **Import from file…**. The preview lets you select data and choose a new or existing game.

For an existing game, the reader filters a temporary copy, maps incoming character IDs to local names and aliases, then merges phrases by language and exact text. **Compare recordings** lists matching lines with playback for each local and incoming take. The default keeps local recordings. Choose either side per line or set all matches at once. The preview shows how many lines will change. Import rechecks selected routes against the reviewed tracks and rejects stale choices. It retires old audio only after commit and only when no other track references the file. If different recordings share a file key, the importer rewrites the PCM header for a fresh key and preserves the samples and rate. The merge uses a SQLite transaction and cleans up newly copied PCM files if the transaction fails. Repeating the import skips duplicate history events. Reading and capture settings are opt-in when merging. Older `.srprofile` packages, character packs and full-profile JSON backups are still supported. Voice models are installed separately. If the selected voice is missing, a single matching full recording can play without the model. Each profile stores its data under `~/Library/Application Support/Subtitle Reader/Dialogue Libraries/<UUID>/`.

## Verification on Mac

The comparison used archived Vision observations from the same frames. Confirmed subtitles followed the normal path through `SubtitleGate` and `Reader.receive` into history. Each scene's dictionary came from its manual transcript, with the speaker column omitted. This measures matching when the target line is present in the TSV. Coverage of a third-party localization depends on the file.

| Scene | Annotated lines | Baseline / history | Duplicates / extra lines | Speaker errors | Improved / worsened by TSV |
| --- | ---: | ---: | ---: | ---: | ---: |
| Separate calibration scene, 5 Hz | 5 | 5 / 5 | 0 / 0 | 0 | 1 / 0 |
| Halifax chase, 1,263 observations, 5 Hz | 81 | 80 / 80 | 0 / 0 | 0 | 2 / 0 |

Eight confirmed chase lines differed from the transcript before matching. Six differed afterward. The baseline and history missed the same line. The window capture test with live synthesis played a PS Remote Play recording locally. [Queue, synthesis and cache measurements](npc-dialogue-audio.md#audio-cache-in-lucias-conversation-with-the-tourists)

In a separate optimized run, importing 100,001 synthetic lines took 1.26 s. The verified database backup was 55,525,376 bytes. Across 200 repetitions per query, 95th-percentile lookup times were 0.012 ms for an exact match, 0.055 ms for an unambiguous correction and 0.057 ms to reject a group of similar candidates.

From the project root, run `bash Tests/Integration/check-dialogue-library.sh` to build the test module and run the Swift suites and macOS window checks. The replay tool in `Tests/RemotePlay/DialogueReplay.swift` takes JSONL observations, a TSV with a text column and an output path for history. To compare a replay with the annotated scene, run `python3 Tests/RemotePlay/score_dialogue.py SCENE annotations.tsv observations.jsonl history.jsonl`. User recordings and third-party subtitle dumps are stored separately from the app bundle.
