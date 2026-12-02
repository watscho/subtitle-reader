# Game profile dialogue library

Open **Characters…**, select the game and choose **Dialogue library**. The catalogue shows each phrase, its language, the characters who say it and how often each one said it. Several characters can share a phrase. Session history records each appearance separately.

![How a captured subtitle reaches session history, character cards and audio playback](assets/dialogue-library.svg)

## Import and preparation

For GTA VI, open **GTA VI subtitles on GitHub** in the library and choose **Code → Download ZIP**. Back in the library, choose **Import Russian and English…** and select the ZIP or its extracted folder. For other tables, use the standard TSV importer.

1. Choose **Import TSV…** and open a local UTF-8 file with headers. In the preview, select the text column and either set the language for the whole file or select a language column. Map the row ID, speaker and category when available. If the file also contains menus or character names, select the categories that hold dialogue.
2. If Russian and English share a row, import the file once per language with the corresponding text column. Reuse the source name when updating an import. A speaker in the TSV links the line to that character at import time. You can assign unsigned lines from the catalogue.
3. Open a character card, check its voice and choose **Prepare character’s lines**. You can close the library during preparation. Switching games stops it. The app also caches completed speech during play. Sessions in the same profile share audio, with separate recordings for different voices, languages and synthesis settings. The current speed and volume apply at playback.
4. In **Session history**, choose a session. Select a corrected line to see the original OCR. You can assign one speaker to one or more selected entries. Suggested speakers for unsigned lines require confirmation. Appearance counts track lines actually shown on screen.

When a subtitle gains a second row, the reader extends the existing history entry and speaks the new fragment. Capture records confirmed dialogue before checking background volume, voice availability or the playback queue. The replay shortcut uses the same audio.

In **Characters…**, **Reset settings…** restores Auto for voice and playback in both languages. The profile infers gender from the name again and keeps names, statuses, history and cached audio. **Sync with TSV** populates cards from the profile's speaker directory and links lines using verified Explorer IDs and text or unambiguous session evidence. Each automatic link shows its source. A full profile export includes the speaker directory. Importing revised text removes outdated links.

## Voice settings

Click the sliders beside a voice. Adjust pitch, speed and volume, then choose an example or type your own line and select **Play sample**. VoiceDesign and VoxCPM2 also accept written delivery instructions. **Save** applies the settings to every character using that voice in the current game. Pitch, speed and volume also apply to cached audio. Changing the delivery instructions creates a separate cache entry the next time the line is synthesized.

## Cached recordings

In **Catalogue** and **Session history**, open **Without audio** and select the lines to record. The **Model** menu sits beside **Record selected**. **Auto** uses the voice assigned by the game profile. Choosing a model saves it immediately in the current game profile. The catalogue and session history share this choice, including after you restart the app. Choose **Auto** in either view to return that game to its profile voices. New games and profiles from earlier builds start on **Auto**. If a saved model is unavailable for a selected language, the menu keeps the preference and shows which language needs a voice. Choose a compatible model or **Auto** to record the selection. The reader uses the assigned voice when it belongs to that model, otherwise it looks for a voice of the same gender in the subtitle language. Each chosen voice uses its saved profile settings.

In **Session history → With audio**, choose **Select all** to select matching entries on every page of the current session. **Regenerate tracks…** and **Delete tracks…** open a list of the distinct recordings used by those entries. Uncheck any takes you want to keep. To regenerate, choose an installed model and confirm. Each take keeps its subtitle language, pitch, speed and volume. A repeated appearance uses the same updated recording. Deleting a recording removes it everywhere the profile uses that take and keeps the subtitles and session entries.

In **Session history**, choose **Without audio → Select all → Record selected** to generate the missing recordings for the entire session. If you entered a search, **Select all** covers its matches on every page. The selection count includes rows on other pages. Use Command-click to adjust individual rows, Shift-click for a range, or **Clear selection** to start over.

Each distinct subtitle uses its language and the selected speaker’s profile settings. If several selected appearances share the same text and language, the first selected appearance in session order with a known speaker supplies the voice. An unknown speaker uses the language default. Finished lines move into **With audio**. You can cancel and run the action again on the remaining lines.

In **Session history**, each row shows **Audio** with a count, or **No audio**. Select one row to open its recordings alongside the final subtitle and original OCR. The first recording uses the final subtitle and starts with the selected speaker’s voice when available. You can change the model, voice and settings before generating. The catalogue and repeated appearances of the same text in the same language share their recordings. Deleting a track updates all of those appearances. Removing the line from the catalogue keeps its recordings accessible from surviving history entries.

In **Catalogue**, choose **All**, **With audio** or **Without audio**. To record every missing line for a character or search, choose **Without audio → Select all → Record selected**. The selection covers every page. With a character filter, shared lines use that character’s voice. With **All characters**, a line linked to one character uses their voice, and unsigned or shared lines use the profile default for the subtitle language. You can stop recording and resume by selecting the remaining lines. Generating audio does not create session history.

Select **With audio** in the catalogue to find lines with saved recordings. A waveform and count show how many tracks belong to a line. Select it to see the voice and play its saved audio. A track remains playable after its voice pack has been removed.

In **Catalogue → With audio**, choose a character or enter a search, then click **Select all**. This selects matching lines on every catalogue page, including imported lines with recordings that have never appeared in a session. Choose **Regenerate tracks…** to pick an installed model, or **Delete tracks…** to remove recordings. The review lists each take once and lets you uncheck individual takes before confirming. Deleting audio keeps the catalogue text, character links and session history.

To create the first recording, select a catalogue line and click **Generate audio…**. The editor opens with the full subtitle and offers installed voices for its language. Confirm with **Generate track**. The recording appears under the line immediately. Creating audio adds no event to session history.

**Regenerate…** opens the settings for one recording. Pick an installed model and voice for the subtitle language, then adjust pitch, speed, volume and, for VoiceDesign or VoxCPM2, delivery instructions. Confirm with **Regenerate track**. The old recording stays available until the new one is ready. **Delete track…** removes the selected recording and preserves the phrase and its history.

For older profiles, the app checks unlabelled PCM files against reproducible synthesis keys, starting with recorded history when you enable the filter. Matching uses the subtitle text and voice assets. Files whose original synthesis configuration cannot be reproduced stay on disk without a guessed label.

## Deletion

- **Characters… → Delete all names…** clears all three tabs in both languages of the selected game. Earlier appearances retain their speaker labels. A character can return with automatic settings after another encounter or TSV sync.
- In **Catalogue**, select a phrase and choose **Delete line…**. In the general library, **Delete entire catalogue…** removes all phrases and TSV links in both languages, including lines outside the current filter. Session history stays accessible. Importing the source again or encountering a line in play can return it to the catalogue.
- In **Session history**, select one or more entries and choose **Delete selected…**. **Delete session…** removes every entry in the selected session. Catalogue text stays available.

## Transfer

Choose **Export full profile** from **Transfer**. The Finder `.srprofile` package contains settings, characters, a consistent SQLite snapshot and completed PCM files. Importing it creates a game with its own ID. The same import action accepts character packs and earlier full-profile JSON backups. Each profile stores its data under `~/Library/Application Support/Subtitle Reader/Dialogue Libraries/<UUID>/`.

## Verification on Mac

The comparison used archived Vision observations from the same frames. Confirmed subtitles followed the normal path through `SubtitleGate` and `Reader.receive` into history. Each scene's dictionary came from its manual transcript, with the speaker column omitted. This measures matching when the target line is present in the TSV. Coverage of a third-party localization depends on the file.

| Scene | Annotated lines | Baseline / history | Duplicates / extra lines | Speaker errors | Improved / worsened by TSV |
| --- | ---: | ---: | ---: | ---: | ---: |
| Separate calibration scene, 5 Hz | 5 | 5 / 5 | 0 / 0 | 0 | 1 / 0 |
| Halifax chase, 1,263 observations, 5 Hz | 81 | 80 / 80 | 0 / 0 | 0 | 2 / 0 |

Eight confirmed chase lines differed from the transcript before matching. Six differed afterward. The baseline and history missed the same line. The window capture test with live synthesis played a PS Remote Play recording locally. [Queue, synthesis and cache measurements](npc-dialogue-audio.md#audio-cache-in-lucias-conversation-with-the-tourists)

In a separate optimized run, importing 100,001 synthetic lines took 1.26 s. The verified database backup was 55,525,376 bytes. Across 200 repetitions per query, 95th-percentile lookup times were 0.012 ms for an exact match, 0.055 ms for an unambiguous correction and 0.057 ms to reject a group of similar candidates.

From the project root, run `bash Tests/Integration/check-dialogue-library.sh` to build the test module and run the Swift suites and macOS window checks. The replay tool in `Tests/RemotePlay/DialogueReplay.swift` takes JSONL observations, a TSV with a text column and an output path for history. To compare a replay with the annotated scene, run `python3 Tests/RemotePlay/score_dialogue.py SCENE annotations.tsv observations.jsonl history.jsonl`. User recordings and third-party subtitle dumps are stored separately from the app bundle.
