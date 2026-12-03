# Voice memory and game dialogue queues

Measured December 3, 2026. Numbers below are for installed local packs on one 48 GiB Mac. No application settings were changed.

## Worker memory in GiB

| Voice | Ready, two runs | Highest startup peak | Live game queue peak | All 23 lines, generation peak | After line 23 |
| --- | ---: | ---: | ---: | ---: | ---: |
| macOS Milena (helper) | 0.003 | 0.003 | 0.009 | 0.008 | 0.008 |
| Kokoro (INT8, EN) | 0.22 | 0.22 | 0.30 | 0.30 | 0.30 |
| Silero (bilingual pack) | 0.88 | 0.88 | 0.93 | 0.92 | 0.92 |
| Qwen3 VoiceDesign 1.7B (4-bit) | 3.17 | 3.21 | 3.28 | 3.28 | 2.97 |
| Qwen3 Base 0.6B (8-bit) | 2.56–5.07 | 5.36 | 4.96 | 4.84 | 4.30 |
| Fish S2 Pro (8-bit) | 12.63–12.65 | 12.65 | 19.99 | 20.11 | 20.11 |
| VoxCPM2 (4-bit LM weights) | 4.55–4.56 | 4.56 | 23.54 | 25.23 | 25.23 |

Qwen Base had its largest peak during initialization. A memory budget for launching this pack must include that peak. The final column measures immediately after the last line. It does not measure idle usage after a timeout.

Piper was not benchmarked. Neither an installed Piper runtime nor an imported Piper voice was present. The macOS row covers only the helper. The three observed system speech services were already running and occupied about 20.1 MiB in total before that live pass. Their individual observed peaks did not rise above baseline. This does not identify the full marginal or cold-start cost of system speech.

## Live scenes

The three scene columns show completed lines out of offered lines and the peak worker footprint in GiB. Every backend completed all four cast lines in the market. Across all 21 live scenes, workers synthesized 129 of the 161 offered lines.

| Voice | Station | Junction | Market | Maximum waiting in market | Market cast lines | Worst market delay to first PCM |
| --- | --- | --- | --- | ---: | ---: | ---: |
| macOS Milena (helper) | 5/5, 0.009 | 8/8, 0.009 | 7/10, 0.009 | 5 | 4/4 | 3.1 s |
| Kokoro (INT8, EN) | 5/5, 0.27 | 8/8, 0.27 | 7/10, 0.30 | 5 | 4/4 | 3.6 s |
| Silero (bilingual pack) | 5/5, 0.92 | 8/8, 0.93 | 6/10, 0.79 | 5 | 4/4 | 2.7 s |
| Qwen3 VoiceDesign 1.7B (4-bit) | 5/5, 3.28 | 7/8, 3.16 | 6/10, 3.19 | 7 | 4/4 | 5.0 s |
| Qwen3 Base 0.6B (8-bit) | 5/5, 4.96 | 8/8, 4.32 | 6/10, 4.47 | 6 | 4/4 | 3.5 s |
| Fish S2 Pro (8-bit) | 5/5, 18.30 | 6/8, 19.80 | 5/10, 19.99 | 7 | 4/4 | 6.4 s |
| VoxCPM2 (4-bit LM weights) | 5/5, 13.87 | 6/8, 19.15 | 6/10, 23.54 | 7 | 4/4 | 7.0 s |

## Queue policy comparison

For this comparison the queue was replayed against the same measured PCM chunk times under three policies. First-audio delay is from subtitle arrival to the first available PCM of a line that played. It excludes skipped lines. The market is shown here. All three scenes and both timings and counts are in the data file.

| Voice | Game with priority, cast / all heard | Game without priority, cast / all heard | FIFO, all heard | Worst first-audio delay, priority / FIFO |
| --- | --- | --- | ---: | ---: |
| macOS Milena (helper) | 4 / 7 | 3 / 8 | 10 | 3.0 s / 6.6 s |
| Kokoro (INT8, EN) | 4 / 7 | 3 / 8 | 10 | 3.4 s / 7.0 s |
| Silero (bilingual pack) | 4 / 6 | 4 / 8 | 10 | 2.6 s / 6.7 s |
| Qwen3 VoiceDesign 1.7B (4-bit) | 4 / 6 | 3 / 7 | 10 | 4.8 s / 10.2 s |
| Qwen3 Base 0.6B (8-bit) | 4 / 6 | 4 / 7 | 10 | 3.4 s / 8.6 s |
| Fish S2 Pro (8-bit) | 4 / 5 | 2 / 6 | 10 | 6.2 s / 17.4 s |
| VoxCPM2 (4-bit LM weights) | 4 / 6 | 2 / 6 | 10 | 7.2 s / 14.8 s |

## Extended VoxCPM2 run

In a fresh worker all 69 lines completed without reaching the 30 GiB cutoff. Worker footprint after each 23-line cycle was 25.21 GiB, 27.10 GiB, 27.13 GiB. Lifetime peak was 27.13 GiB. After 10 seconds without further work the worker held 27.07 GiB. Persistence across an idle interval alone does not establish a leak.

## What was measured

Apple M5 Pro, 48 GiB unified memory, macOS 27.2.1 (26B131), Subtitle Reader 1.5.1 (70). The initial system swap usage was zero. GiB means 1,073,741,824 bytes. The table reports each synthesis worker's macOS physical footprint from `proc_pid_rusage`. It is neither model size on disk nor the whole app's memory. CPU and GPU memory were not added together. The metric is the memory macOS charges to the process, with no separate GPU attribution. The desktop, capture, OCR, persistence and audio-device buffers are outside this measurement.

Each backend ran alone, in a newly launched worker for each pass, without downloading weights or reading cached audio. Machine-wide file caches were not flushed. The Python workers finish a built-in warm-up before reporting ready. The macOS helper reports ready before its first utterance. Each pass keeps the worker alive between scenes. Scene maxima include retained allocations from preceding scenes. Process lifetime peaks come from the kernel. Sampling every approximately 50 ms estimates individual scene or generation peaks when the earlier lifetime peak was higher. A reported peak is an observation from this run, not an upper bound.

| Scene | Arrivals | Dialogue |
| --- | --- | --- |
| Station | 5 lines over 14 s | Jason and Lucia look for a missing bag before their train leaves. |
| Junction | 8 lines over 4 s | The bridge is closing and the two characters speak over one another. |
| Market | 10 lines over 6 s | Four cast lines compete with six interjections from vendors, passengers and a driver. |

All backends used Russian except Kokoro, which used an English translation with the same timing and roles. VoiceDesign, VoxCPM2, Fish, Silero and Kokoro alternated two installed voices. Qwen Base used its one Russian reference voice and macOS used Milena. The worker received Game-mode compact pauses and used its own default delivery logic. There were no saved tracks, manual delivery prompts or per-character pitch changes. Voices and presets can affect the results.

The all-lines pass synthesized all 23 lines regardless of the queue, drained PCM immediately and retained timings rather than audio. The live pass injected the same subtitles in wall-clock time. The **production Swift game queue** selected which lines were actually synthesized, with both cast members eligible for priority. Playback was silent. The harness consumed PCM as it arrived at the build's default game rates (Fish 1.00×, VoxCPM2 1.15×, both Qwen packs 1.25×, others 1.12× with the production adaptive pace). Subtitles cleared two seconds after each scene's last arrival. Scenes drained before the next one started. Results represent synthesis and queue behavior without a running game, capture, physical audio output, or the app's three-buffer device backpressure.

## Why VoxCPM2 kept memory after speech

On December 3 we repeated the dense dialogue workload on the same M5 Pro with 48 GiB. These were diagnostic runs of the packaged build 70 worker. The app and installed packs were unchanged. MLX reported active array storage and buffers it already considered free. macOS reported the process footprint and its lifetime high-water mark. These are different measures and should not be added together.

After line 23 VoxCPM2 held **25.20 GiB**. MLX reported **2.14 GiB** active and **22.82 GiB** cached for possible reuse. At that idle boundary, one call to `mx.clear_cache()` took 437 ms. After 0.5 seconds the same process held **2.38 GiB** with zero bytes in the free cache. It generated the first line again without reloading weights. The PCM digest, length and sample rate matched.

### A smaller reserve during generation

The comparison used a fresh worker with MLX's default free cache and another with `mx.set_cache_limit(512 * 1024**2)` before loading weights. On this Mac the previous limit reported in the Vox trial was 45.6 GiB. This was a ceiling, not memory allocated at launch. The limit on free buffers is not a hard limit on process memory. MLX reclaims excess free storage at a subsequent allocation, including inside a long generation. Active weights and in-flight computation still need memory. See the [MLX free cache limit](https://ml-explore.github.io/mlx/build/html/python/_autosummary/mlx.core.set_cache_limit.html) and [cache clearing API](https://ml-explore.github.io/mlx/build/html/python/_autosummary/mlx.core.clear_cache.html).

All memory figures below are GiB. Peak includes load, warm-up and synthesis through line 23. The end columns measure the instant after line 23. Each row compares the same 23 Russian requests, speakers and order. The final column counts byte-identical generated mono PCM, including equal sample rate and length.

| Backend | Default peak | Limited peak | Default end | Limited end | Matching audio |
| --- | ---: | ---: | ---: | ---: | ---: |
| VoxCPM2 | 25.20 | 4.14 | 25.20 | 3.19 | 23/23 |
| Fish S2 Pro | 20.11 | 9.26 | 20.11 | 7.69 | 23/23 |
| VoiceDesign 1.7B | 3.28 | 3.16 | 2.99 | 2.95 | 23/23 |
| Qwen Base 0.6B (fixed seed) | 5.32 | 3.79 | 4.27 | 2.68 | 23/23 |

| Default worker at end of run | Active MLX storage | Free MLX cache | Footprint 0.5 s after clear | Clear time, ms |
| --- | ---: | ---: | ---: | ---: |
| VoxCPM2 | 2.14 | 22.82 | 2.38 | 437 |
| Fish S2 Pro | 6.61 | 13.21 | 6.90 | 75 |
| VoiceDesign 1.7B | 2.21 | 0.03 | 2.44 | 1 |
| Qwen Base 0.6B (fixed seed) | 1.92 | 0.03 | 2.16 | 2 |

| Backend | Median first PCM, default (ms) | Median first PCM, limited (ms) | P95 default (ms) | P95 limited (ms) | Total generation, default / limited (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| VoxCPM2 | 524 | 528 | 729 | 688 | 11.6 / 11.1 |
| Fish S2 Pro | 586 | 605 | 632 | 661 | 46.4 / 47.9 |
| VoiceDesign 1.7B | 86 | 113 | 100 | 138 | 18.8 / 24.3 |
| Qwen Base 0.6B (fixed seed) | 220 | 244 | 231 | 287 | 14.2 / 15.8 |

The limited Vox worker repeated the 23 lines three times. All 69 PCM digests matched their corresponding control line. Its lifetime peak through line 69 was **4.29 GiB** and its footprint on finishing was **3.20 GiB**. A separate 148-character Russian subtitle took 11.8 seconds of audio. Default and limited workers peaked at **10.21 and 5.55 GiB** through that single utterance and produced identical PCM. Time to first audio on that longer line was 3.40 versus 3.64 seconds. Its higher peak reflects the extra arrays needed to synthesize a longer line.

The current Vox implementation collects latent patches and decodes the waveform once per utterance. Its Python generator yields only after decoding. A limit applied before loading the model can reclaim intermediate free buffers during generation without waiting for a PCM packet. Clearing the app's audio buffers cannot reclaim MLX storage. A low-memory policy for the app must also account for all its other workers.

Qwen Base does not fix its sampling seed in the packaged worker. Its initial uncontrolled trial did not produce matching waveforms across the two fresh processes. We repeated both policies with identical random seeds before each request. The Qwen Base table rows show this matched comparison. No seed behavior was changed in the app.

VoxCPM2, Fish and VoiceDesign already fix their seeds. VoiceDesign saved just 0.12 GiB at peak and the limited pass took longer overall, so these trials do not support a universal 512 MiB reserve.

The first-PCM clock began at request dispatch and ended at the first JSON audio message in the diagnostic sink. It excludes the game queue, audio hardware and disk cache. We used the real packaged synthesis and conversion code with synthetic stdin and a sink that hashed PCM as it arrived. Only a single trial per policy was made, so small timing differences are not a latency guarantee. The guard would stop any trial above 31 GiB. None reached that cutoff. We did not induce system memory pressure. The stored [diagnostic traces](voice-memory-allocator-data.json.gz) include the input fixture reference, package versions, worker digest, a per-line PCM digest and all memory observations. Silero, Kokoro, Piper and macOS speech do not use this MLX allocator.

## Reproduction and evidence

The [benchmark commands and scripts](../../Tools/voice-benchmark/README.md) use the [bilingual scene fixture](../../Tools/voice-benchmark/scenes.tsv). The [compressed JSON measurements](voice-memory-queues-data.json.gz) include per-line memory, PCM timings, all live dispatches and policy replays. System service PIDs are omitted from the archive.
