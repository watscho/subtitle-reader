# GTA VI dubbing workflow and token budget

The completed archive keeps the English Ogg files in `en/`, the raw WAV files in `ru/`, and the bilingual source files and directly referenced evidence under those directories. The manifest points to the raw files. The full `.srpack` contains the verified gain-adjusted audio. Manifest (`dialogue-dubbing/manifest.json`) · Full profile (`dialogue-dubbing/GTA VI - Russian dubbing full.srpack`) · Cleanup verification (`dialogue-dubbing/ru/metadata/profile/cleanup-verification.json`)

## Profile size

The 31.41 GB profile contains 30.74 GB of 48 kHz mono 16-bit PCM, about 89 hours across 119,627 clips. The database, profile metadata, and record headers account for 0.67 GB. The original English Opus files together occupy 2.79 GB.

Zstandard level 3 compressed the entire existing profile to 24.71 GB in a streaming test. The audio codec estimates use 260 clips sampled from the actual profile, stratified by duration and original versus synthesized audio. The estimates retain the present database and record overhead.

| Encoding | Estimated full profile |
| --- | ---: |
| FLAC, level 5 | 13.20 GB |
| AAC, 48 kbps | 2.86 GB |
| Opus VBR, 48 kbps | 2.65 GB |
| Opus VBR, 32 kbps | 2.01 GB |

The completed 48 kbps AAC profile is **3.19 GB**. Since build 97, Subtitle Reader retains the AAC files after import and decodes the selected clip on playback. The recording keys and SQLite database match the PCM archive. Existing PCM files use the same playback entry point. The repacker in `Tools/CompressProfileAudio.swift` uses Core Audio and checks each recording's duration before writing the new archive. [AAC profile release](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.0) · Archive verification (`dialogue-dubbing/ru/metadata/profile/aac-verification.json`) · Import and playback (`dialogue-dubbing/ru/metadata/profile/aac-import.log`)

## Profile distribution

**Characters… → Ready-made profiles** offers two archives from the [1.7.7 release](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.7) in numbered parts. **Profile 1** (two parts) holds the 119,627 recordings produced by the workflow below and adds 11,666 scene entries for 3,012 repeated lines. **Profile 2 (new)** (five parts) holds 350,493 recordings, mostly from a third-party AI dub. Versions 1.7.0–1.7.6 download the previous archive from the [1.7.0 release](https://github.com/watscho/subtitle-reader/releases/tag/v1.7.0), so its files must stay there. The [download manifest](../Sources/ReadyProfileDownload.swift) pins the size and SHA-256 of each archive independently of the app installer. Each part is below GitHub's 2 GiB asset limit. The app streams the parts into one temporary archive and verifies its full SHA-256 before opening the SQLite catalogue. It installs the archive as a separate profile and uses a saved catalogue identifier to open the installed copy on subsequent visits. [GitHub release limits](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases#storage-and-bandwidth-quotas)

Since 1.7.1, Subtitle Reader reports live byte counts and saves the partial archive under Application Support. Resume skips completed parts and requests only the remaining bytes in the current part. If a server sends a full response to a range request, the reader restarts that part at its original boundary. Cancel removes the saved file. Installation removes it after the verified profile is ready.

To validate a replacement archive, check the complete file hash, the count of distinct recording keys, and the catalogue integrity checks during import. The release catalogue is a delivery manifest. Reading settings, subtitle text and audio routing come from the verified profile.

## Production workflow

The workflow below records the project layout used during production. Its run folders and other historical working files were moved to macOS Trash when the archive was consolidated.

The cloud model prepares short performance directions. The Mac measures the source audio, synthesizes the Russian speech, sets playback loudness, checks the result, and publishes the WAV. The main saving comes from preparing each direction once and reusing it for every render, retry, and playback. The first three 10,000-line prompt runs each used about 1.5 million recorded model tokens. A separate production run subsequently synthesized 48,552 WAVs with zero new Luna requests.

## What each stage uses

| Stage | Where it runs | Inputs and outputs |
| --- | --- | --- |
| Match subtitles | Local catalogue tools | Link the original Ogg Opus audio ID to the English and Russian TSV rows. Keep both texts, the subtitle match status, and the original audio hash in `manifest.json`. Repeated subtitle text can have distinct audio IDs. |
| Measure original audio | Local Python | Read the English audio and measure duration, voiced pitch, pitch over four time intervals, and internal pauses. Save the measurements with the source row. |
| Select a voice | Local metadata and audio analysis | Use verified history, character and branch hints, the local audio classifier, and pitch where available. Record the basis of each choice. A single signal produces a provisional recommendation. Keep conflicting or insufficient evidence available for review. |
| Prepare delivery | GPT-6 Luna High through Codex CLI | Send both subtitle texts, character or scene context, and compact acoustic measurements. The response contains `emotion`, `pace`, and a short `voiceDirection` for each row. The Russian TSV text remains the exact synthesis input. |
| Render | Local VoxCPM2 on the Mac | Send the saved Russian text, selected voice, and direction to an installed model worker. Publish a raw WAV and a playback WAV with the current loudness profile. |
| Check and publish | Local scripts, FFmpeg, and Whisper | Check source and output hashes, saved requests, file format, and duration. Compare local speech recognition with the Russian subtitle. Store the WAV paths and review status in the catalogue. |

Luna received text and acoustic measurements. The English recordings stayed on the Mac. GPT-6.2 Sol Medium was used in a separate comparison of ten lines alongside Luna Medium. The reports for the production runs identify the preparation model as `gpt-6-luna` with reasoning effort set to `high`. See the Sol and Luna comparison (`dialogue-dubbing/subtitle-reader-handoff-2026-12-03.md`) and the first production report (`dialogue-dubbing/run-1000-luna-high/report.json`).

The English Parakeet v2 recovery used GPT-6.2 Sol High for new directions and a separate small draft-translation request. Both Codex CLI calls requested the Ultrafast service tier. The manifest keeps the model, reasoning effort, and requested tier with the direction. CLI completion events did not report the applied server tier. The two completed requests took 37.55 and 12.29 seconds and reported 99,624 input plus output tokens, including 66,688 cached input tokens. A stopped retry did not report usage. VoxCPM2 rendered the prepared lines locally with the same two workers and loudness profile. Official subtitle preparation (`dialogue-dubbing/run-recovered-english-v2/prompts-summary.json`)

## How we reduced the prompt budget

1. **Batch 200 rows per request.** The first 1,000 directions used ten requests of 100. The compact version sends two publication groups of 100 in each request, so 1,000 directions take five requests. The final request can be smaller. The WAV publication checkpoint remains 100 clips.
2. **Send compact evidence.** Each row is a short array with a request-local number, a character code, a scene index, both texts, the duration, pauses, and pitch by time interval. A shared scene list replaces repeated scene strings. Common character names and voice classes use short codes.
3. **Keep request setup consistent.** The compact script starts an ephemeral Codex CLI session with a fixed working directory, fixed instructions, and a small JSON output schema. It disables plugins, apps, browser and computer use, shell execution, and web search for these requests. The prompt contract leaves repository exploration and audio processing to the local scripts.
4. **Return only the delivery data.** The schema asks for the row number, emotion, pace, and direction. The local script verifies exactly one response for every input row, maps the numbers back to permanent audio IDs, and records the usage from the completed model call.
5. **Checkpoint the prepared direction and request.** The local workflow saves completed responses with an input SHA-256. On resume it reuses a completed response when the input hash agrees. Once the direction reaches the catalogue, rendering reads the saved request. Choosing a voice later can fill the speaker field while keeping the same Russian text and direction.
6. **Keep retries and audio processing local.** Rechecks, WAV export, gain adjustment, and retries can run without sending the subtitle or recording back to Luna. The renderer can reuse a staged take when its request and raw WAV hash match.

The stable request prefix also made some input eligible for the provider's prompt cache. The optimized third thousand recorded **zero cached input tokens** and still used **52.6% fewer total tokens** than the first thousand. That comparison demonstrates the effect of compact requests independently of a reported cache hit. Later runs reported cache hits on part of the input. Implementation details are in the compact prompt runner (`dialogue-dubbing/workflow/prompts_lean.py`).

## Measurements from the run reports

The total in this table is the reported input plus output tokens for the completed prompt requests. Cached input is already part of input. Reported reasoning tokens are part of output. A dash in the last row reflects an empty usage record for local synthesis.

| Batch | Directions or WAVs | Model requests | Input | Cached part of input | Output | Total | Tokens per line |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| First 1,000 (`dialogue-dubbing/run-1000-luna-high/report.json`) | 1,000 | 10 | 265,888 | 39,424 | 46,221 | 312,109 | 312.1 |
| Second 1,000 (`dialogue-dubbing/run-2000-luna-high/report.json`) | 1,000 | 10 | 260,927 | 78,848 | 47,299 | 308,226 | 308.2 |
| Third 1,000 with compact prompts (`dialogue-dubbing/run-3000-luna-high/report.json`) | 1,000 | 5 | 106,874 | 0 | 41,204 | 148,078 | 148.1 |
| First 10,000 (`dialogue-dubbing/run-13000-luna-high/prompt-preparation-report.json`) | 10,000 | 50 | 1,072,902 | 191,360 | 404,058 | 1,476,960 | 147.7 |
| Second 10,000 (`dialogue-dubbing/run-23000-luna-high/prompt-preparation-report.json`) | 10,000 | 50 | 1,107,686 | 241,280 | 402,185 | 1,509,871 | 151.0 |
| Third 10,000 (`dialogue-dubbing/run-33000-luna-high/prompt-preparation-report.json`) | 10,000 | 50 | 1,104,279 | 208,000 | 394,684 | 1,498,963 | 149.9 |
| Overnight prompt preparation (`dialogue-dubbing/run-116826-luna-high/prompt-preparation-report.json`) | 83,826 | 420 | 9,038,346 | 2,936,960 | 3,247,888 | 12,286,234 | 146.6 |
| Recovered bilingual matches (`dialogue-dubbing/run-117642-luna-high/prompt-preparation-report.json`) | 816 | 5 | 121,973 | 8,320 | 36,982 | 158,955 | 194.8 |
| Local synthesis from saved requests (`dialogue-dubbing/run-ready-48552/report.json`) | 48,552 | 0 | — | — | — | 0 | 0 |

A clean 10,000-line preparation run took approximately 63–66 minutes across the three measured sets. The nightly 83,826-line preparation took about 4 hours 12 minutes at the prompt stage. These measurements cover the model work recorded by that workflow. The signed-in Codex account quota also covers interactive chats and other Codex work. Its displayed percentage is account-wide and separate from the per-run JSON token counts. The reports establish token usage and local processing time. They do not establish a dollar charge per batch.

## How a prepared line becomes a playable WAV

The catalogue stores a permanent `audio_id`, source and subtitle IDs, English and Russian text, source and output audio paths, and hashes. The Russian generation request stores the exact spoken text, selected preset, and `voiceDirection`. The direction and request IDs make it possible to reuse the same material across machines or engines while preserving its provenance.

For a subtitle with a bracketed language annotation, the catalogue keeps the full subtitle in `ru.text` for lookup and stores the spoken portion separately in `ru.spoken_text`. The generation request and speech check use that spoken portion. Archive selections can supply it as `spokenText` while keeping the full subtitle as `text`. Older selections use `text` for both fields.

The local production runner groups clips in hundreds and uses two persistent VoxCPM2 workers. This was the fastest configuration in the initial Mac comparison. Measured batch times were about 84 seconds with one worker, 60 with two, 70 with three, and 74 with four. The groups contained different clips. GPU device utilization reached 93–98% in a separate sample with two workers, while system memory pressure stayed normal. See the local hardware measurements (`dialogue-dubbing/README.md#bulk-render-profiling`).

The current gain profile, `dialogue-gain-v2`, moves quiet speech toward **−23 LUFS**, with up to **+7 dB** and a target boosted true peak ceiling of **−2.1 dBTP**. The original rendered files live in `ru/`. The playback copies live in `ru-leveled/`. The manifest records the original path and hash alongside the effective playback path, hash, and gain. Takes that need no gain are linked byte-for-byte. Restarting a batch checks the saved raw and adjusted hashes before reusing them.

When the original recording is approved for an entry with an unknown voice, the catalogue publishes it as a 48 kHz mono playback WAV in `ru/` at the source level. The Russian subtitle and the original audio ID stay paired. The `original_audio_published` status keeps the entry out of synthesis, and `ru.source_playback` records the Ogg path, source hash, and decoded PCM hash. The checkpoint counts original playback WAVs separately from synthesized Russian WAVs. Publication report (`dialogue-dubbing/review/original-voice-fallback/report.json`)

Approved nonverbal recordings use the same playback format and record `source_without_words` as their reason. Their existing subtitle fields are preserved. Subtitle Reader uses Russian subtitle text to trigger an imported recording. The catalogue keeps clips without that text accessible by audio ID, and the checkpoint reports their count. Nonverbal audio publication (`dialogue-dubbing/review/original-nonverbal-playback-354/report.json`)

The approved fallback for clips with unresolved subtitles uses the same playback format and records `unresolved_source_subtitle` as its reason. The original subtitle match evidence stays in the manifest. These recordings are available by audio ID, with the Russian subtitle field left empty. Unresolved subtitle audio publication (`dialogue-dubbing/review/original-subtitle-fallback-2483/report.json`)

Before a group is published, the runner checks the WAV and runs local Whisper. The catalogue update records the WAV and its recognition outcome together. A final run verifier checks the source and output hashes again, checks the exact synthesis requests, and checks the expected file inventory. Whisper comparisons aid triage. A large difference or short recognition is a reason to listen. A successful checksum and format check proves file integrity.

## Resume the workflow

Work from the project root. The scripts, detailed reports, source audio, and playback WAVs live in the local `dialogue-dubbing/` directory.

- Inspect the master catalogue and the run's `readiness.json`, `render.log`, and `batch-*/complete.json` files for published progress.
- Resume a prepared batch with the same render command. The shared lock serializes publication. When a queue records a predecessor, the runner checks its successful verification before starting.
- Use the prompt stage for a selection with bilingual text and missing directions. Saved directions can go straight to the render stage after a voice has been selected.
- Use the separate evidence reports to resolve missing or ambiguous subtitles, and keep provisional voice choices labeled with their basis. The local English recognition pass preserves the audio hash and proposed transcript for comparison with the official TSVs.

```sh
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --next-10000
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --next-1579
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --queue run-voice-single-signal-41264
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --queue run-voice-conflict-7486
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --queue run-recovered-voice-139
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --queue run-voice-short-repeat-1677
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --queue run-recovered-turbo-63
caffeinate -i python3 -B -u dialogue-dubbing/workflow/render_ready.py --queue run-draft-translations-voice-41
```

These are the existing queue names. Run them in the listed order. After the final queue releases the publication lock, run `python3 -B dialogue-dubbing/workflow/audit_catalogue.py` to verify source and playback hashes across the complete catalogue and inventory the unresolved entries. The result is saved to `dialogue-dubbing/review/catalogue-audit.json`. Each saved WAV in the catalogue is available for an updated game pack. The `.srpack` already imported into Subtitle Reader is a snapshot from its build time. At runtime the reader plays the imported recording when the recognized Russian subtitle matches its text, and can synthesize other recognized lines from an installed voice. The game itself supplies the displayed subtitle language. See the [profile import guide](../README.md#move-a-voiced-profile-to-another-mac).
