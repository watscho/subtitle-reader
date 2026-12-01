# Character voices in Game mode

1. Enable subtitles and speaker names in the game. Choose **Game** mode in Subtitle Reader.
2. With PS Remote Play, select its window and wait for dialogue in the preview. Draw a capture region that includes speaker names and all rows of overlapping subtitles.
3. Open **Characters…**, select your game profile, then choose the subtitle language. Set the default male and female voices from the installed packs.

Subtitle Reader adds confirmed speaker names to **New**. Approve a character to keep the entry in **Approved**, or select an installed voice in that row. **Block** removes an incorrect OCR label from character routing. Use **Muted** to skip every line of a recognized character.

## Combine duplicate names

Open **Merge with…** on the duplicate and select the name you want to keep. The list includes characters in the same game profile and subtitle language. The selected character keeps their name, voice, playback mode, and approval status. The other spelling appears under that character and can still be found with the search field.

## Mix foreground and background voices

The **Playback** menu controls each character. **Auto** puts known, unapproved and unassigned GTA VI crowd roles in the background. **Foreground** uses the main voice level, and **Background** uses softened treble and the background slider. **Muted** skips the character's lines.

**Background voice volume** is relative to the main voice level and starts at **25%**. At **0%**, Subtitle Reader skips new background lines, removes waiting background lines, and stops a background line already playing. The app remembers the slider value.

**Prioritize character dialogue** is on by default for GTA VI. When the queue falls behind, waiting foreground dialogue takes priority. At normal pace the reader can still play background chatter between main lines.

## Diagnose playback delay

The local system log shows separate timings for capture, queue wait, the first PCM buffer, and scheduling it for playback. It records the voice identifier and millisecond values.

```sh
log stream --info --predicate 'subsystem == "local.subtitlesreader.reader" AND category == "SpeechTiming"'
```

During development, a standalone replay of one crowded GTA VI scene reached audio scheduling for a foreground line in **0.55 s** with priority enabled and **3.83 s** with priority disabled. Both runs used warm VoiceDesign at 1.25×. The priority run skipped one waiting crowd line. These timings start when a subtitle has been confirmed and end when the first buffer is scheduled. [Warm synthesis results for all built-in voices](../CHANGELOG.md#voice-latency)
