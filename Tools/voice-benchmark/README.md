# Benchmarking voice memory and dialogue queues on macOS

Run from the repository root on the Mac that has the app and voice packs installed. This uses the workers from the built app and does not change the selected voices, play through the speakers, or save generated audio. Use a new results directory for each run.

Both Python commands default to the bundle in `build`. To compare builds, set `SUBTITLE_READER_BENCHMARK_APP` to the absolute path of each `.app` in turn. The harness uses that bundle's VoxCPM2 and Fish bootstrap when present. Each trace records the actual worker command. The all-lines pass also records each utterance's PCM SHA-256 and the number of PCM bytes at each sample rate.

```sh
out=$(mktemp -d)
python3 -B Tools/voice-benchmark/measure.py "$out" silero kokoro macos qwen-design qwen voxcpm2 fish-s2-pro
python3 -B Tools/voice-benchmark/live.py "$out" macos voxcpm2 fish-s2-pro qwen-design qwen silero kokoro
swiftc Sources/AppLanguage.swift Sources/SubtitleLine.swift Sources/SubtitleQueue.swift Tools/voice-benchmark/Replay.swift -o "$out/replay"
"$out/replay" "$out"/{macos,kokoro,silero,qwen-design,qwen,voxcpm2,fish-s2-pro}.json > "$out/policies.json"
```

1. The first pass measures every line in the bilingual fixture, with one persistent worker per backend. Its JSON records physical footprint in bytes, time to receive each PCM chunk and that chunk's duration in seconds. Services used by macOS speech are separate processes. Passing individual backend names runs a subset.
2. The second pass starts fresh workers. It injects timed subtitles into the production game queue, sends only the selected lines to synthesis and consumes the generated PCM on a wall-clock model of playback. The Swift adapter calls the app's queue and pace code. Each scene records its completed lines, time to first audio, largest waiting queue, process peak and end time. This pass needs complete first-pass traces for the named models.
3. The optional replay uses the first-pass recordings of chunk timing to compare the same audio with cast priority enabled, disabled and FIFO. FIFO is a queue comparison at the same backend speed. It does not reproduce all settings of the app's Movie mode. Live and replay output can differ because of generation variability and scheduling.

An extended pressure test can repeat the fixture in a fresh worker. On the reference 48 GiB machine the cutoff below stops the benchmark worker if a sample reaches 30 GiB. Select a lower limit on a smaller Mac. Sampling is periodic, so it is not a hard allocation limit.

```sh
python3 -B Tools/voice-benchmark/measure.py "$out/extended" voxcpm2 --cycles 3 --stop-gib 30 --idle-seconds 10
```

## Replaying the scenes through the Mac audio player

The optional [VoiceScenePlayback test](../../Tests/Integration/VoiceScenePlayback.swift) injects recognized frames into the app's Reader with an isolated game profile, both cast roles enabled and playback volume set to zero. It needs an audio output and the bilingual Silero pack. Run the native suite once per language from the repository root. Use a fresh results directory if you skipped the worker tests.

```sh
out=${out:-$(mktemp -d)}
SUBTITLE_TEST_VOICE_SCENES=ru bash Tests/Integration/check-dialogue-library.sh | tee "$out/reader-ru.txt"
SUBTITLE_TEST_VOICE_SCENES=en bash Tests/Integration/check-dialogue-library.sh | tee "$out/reader-en.txt"
```

Each run prints the one-based fixture rows the player finished for each scene. It fills any missing recordings, applies critical pressure through the app's handler and replays the same timed arrivals. It then plays all 23 cached lines separately to check completion and duration without queue omissions. The launcher counts worker starts throughout. The test neither captures the screen nor induces system memory pressure.

To measure time from a recognized frame's arrival to the first scheduled player buffer, collect the app's timing events soon after the two successful runs. The parser matches the process ID, completed rows and voices. It writes a row for every scheduled line, the median and the nearest-rank P95. Expired lines have a separate count. The `route` field identifies a selected recording (`library`), a generated cache hit (`cache`), speech prepared during the previous line (`prepared`) or fresh synthesis (`synthesis`). Match repeated text by the `occurrence` ID. Before build 110, `synthesis` could include natural cache hits. Totals sum the app’s four integer-millisecond measurements and can undercount elapsed time by less than four milliseconds. The measurement ends at scheduling and excludes the audio device's output latency.

```sh
/usr/bin/log show --last 1h --info --style ndjson \
  --predicate 'process == "VoiceScenePlayback" AND subsystem == "local.subtitlesreader.reader" AND category == "SpeechTiming"' \
  > "$out/reader-timing.ndjson"
for language in ru en; do
  python3 Tools/voice-benchmark/reader_latency.py "$out/reader-timing.ndjson" \
    "$out/reader-$language.txt" "$out/reader-$language-latency.json"
done
```

## Comparing two builds

For paired latency and footprint measurements, set `old` and `new` to the paths of two app bundles, and `out` to a new temporary directory. The following starts a fresh process per model and build and alternates the order across five pairs. A 31 GiB sampling cutoff was used on the 48 GiB reference Mac. Lower it on smaller machines.

```sh
for n in 1 2 3 4 5; do
    if [ $((n % 2)) = 1 ]; then order="old new"; else order="new old"; fi
    for tag in $order; do
        if [ "$tag" = old ]; then app="$old"; else app="$new"; fi
        SUBTITLE_READER_BENCHMARK_APP="$app" python3 -B Tools/voice-benchmark/measure.py \
            "$out/$tag-$n" voxcpm2 fish-s2-pro --stop-gib 31 || exit 1
    done
done
```

Use Bash for this example. The recorded `ready_s` begins before launch and includes model loading and warm-up. For a warm utterance, the first `chunks` timestamp is the time from request dispatch to the first PCM message. Use the kernel lifetime peak for the entire run, including startup. Compare `pcm_format` and `pcm_sha256` per utterance to check that a memory change preserved the complete sound.
