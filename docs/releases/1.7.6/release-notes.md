Subtitle Reader 1.7.6 starts speaking sooner after a subtitle appears.

- **Faster start.** New text is read on its first frame, and playback no longer loses 75–85 ms at the start of each line. In live window tests with a warm Silero voice, the median time from the first visible frame to the first sound fell from 329 to 191 ms for separate lines and from 775 to 539 ms in fast exchanges.
- **Fewer repeats and split lines.** A visible line no longer plays twice when recognition switches between «Мэнди» and «Манди». A short last word stays with its subtitle. A line that the game types letter by letter is read once it is complete.
- **Audio output.** If the output changes during a line, the line continues on the new device.
- **TeraTTSv2** warms at game start even during a memory warning, and its four voices share one worker for up to 30 seconds of idle time.
- **Speaker names.** Every Game mode profile can match subtitle speakers against a second window region. Reopening the saved window restores both regions and the **Use speaker name** checkbox.

The timings cover three GTA VI video excerpts and two generated clips, 124 lines in total. This build has not been timed on a live PS Remote Play session. After a memory warning, starting Silero again can still take about 2.7 seconds, and a reply can still wait up to 1.3 seconds for the previous line to finish.

[Measurements and limits](https://github.com/watscho/subtitle-reader/blob/v1.7.6/docs/research/subtitle-to-sound-dec25.md) · [Verification results](https://github.com/watscho/subtitle-reader/blob/v1.7.6/docs/progress.md#verification-results) · [Changelog](https://github.com/watscho/subtitle-reader/blob/v1.7.6/CHANGELOG.md) · [All changes](https://github.com/watscho/subtitle-reader/compare/v1.7.5...v1.7.6)

## Installation

Apple silicon · macOS 15 or later · Build 127

Quit Subtitle Reader, open **Subtitle-Reader.dmg** and drag the app into Applications. Your saved regions, profiles and installed voice packs carry over. The app is ad hoc signed, so macOS may ask you to approve the first launch and Screen Recording access again.

SHA-256: `@SHA@`
