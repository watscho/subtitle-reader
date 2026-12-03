# Game speech memory and playback in build 71

This report compares local builds 1.5.1 (70) and (71) on an Apple M5 Pro with 48 GiB of unified memory, running macOS 27.2.1. Build 72 shipped these changes as version 1.5.2. See the [release write-up](voice-memory-postmortem.md) for the implementation and release context. Physical footprint is the macOS kernel's process measurement. GiB means 2³⁰ bytes. A worker's footprint includes its model, runtime, active calculations and reusable buffers. A reduction in that footprint makes memory available to the system. We did not measure a game's frame rate or memory allocations.

## When the model is in memory

The reader first looks for a matching recording or the player's manual choice. A hit streams from disk. A live cache miss starts just the engine that will generate the line. Audio can start as soon as a packet is available, while the reader writes the remaining packets. The completed file is published atomically. A cancelled partial recording cannot replace a completed one.

VoxCPM2 and Fish S2 Pro now limit their pool of unused MLX buffers to 512 MiB before loading the weights. The limit applies as the allocator reuses or frees buffers within a line. The weights, active calculations and some working storage still have to fit. Each worker unloads after 60 seconds without generation. A cache read leaves its deadline unchanged. A new request on that process cancels the old deadline. The deadline includes time the Mac spends asleep. Pressing **Stop** releases idle voice processes immediately. A separately requested library recording can finish.

On a macOS memory warning the reader releases idle workers and asks a busy limited MLX worker to trim its free cache at the next safe request boundary. A critical signal immediately blocks new synthesis. After 350 ms the reader rechecks pressure. If the signal persists it skips the unfinished live line and stops its worker, including before its first audio packet. Completed files remain playable. Manual library work pauses and can resume when pressure returns to normal. The live queue does not retry a skipped turn after recovery.

## Memory and sound

| Test | Build 70 peak | Build 71 peak | Candidate check |
| --- | ---: | ---: | --- |
| VoxCPM2, 69 consecutive short lines | 27.16 GiB | 3.87 GiB | Under 5 GiB, 69/69 PCM matches |
| VoxCPM2, one 148-character line | 10.20 GiB | 5.41 GiB | Under 6 GiB, identical PCM |
| Fish S2 Pro, 23 lines, largest of seven runs | 20.13 GiB | 9.29 GiB | Under 10 GiB, 23/23 PCM matches in each candidate run |

After the 69-line run, the direct Vox worker held 27.10 GiB on build 70 and 2.82 GiB on build 71 after 10 seconds. These workers were launched directly to measure the allocator. The application-owned worker's 60-second expiry was tested separately. The historical build 70 run peaked at 27.13 GiB. The longer Vox line produced 11.84 seconds of identical mono audio. It delivered its first PCM after 9.47 and 9.67 seconds, respectively. Vox returns a completed waveform per utterance, so a long line can take appreciably longer to start. All sound comparisons checked sample rate, byte length and PCM SHA-256.

## Warm latency and cold startup

Each pair used fresh workers, alternating which build ran first. The original five pairs were interrupted by a drained battery. Pair 4 showed a sharp slowdown during the control and pair 5 crossed a 154-second low-power sleep. We kept every trace and repeated both pairs on AC power. The table uses pairs 1, 2, 3, 6 and 7. Warm times start at request dispatch and stop at the worker's first audio packet. The pooled values cover 115 lines per build and engine. P95 uses nearest rank. Paired changes are the median of each run's change. Startup includes model initialization and warm-up before the worker signalled ready.

| Engine | Pooled warm median, 70 → 71 | Pooled warm P95, 70 → 71 | Paired change, median / P95 | Median cold startup, 70 → 71 |
| --- | ---: | ---: | ---: | ---: |
| VoxCPM2 | 554 → 523 ms | 806 → 771 ms | -18 / -48 ms | 2.14 → 2.76 s |
| Fish S2 Pro | 637 → 620 ms | 1,049 → 683 ms | -28 / -27 ms | 4.05 → 3.50 s |

The proposed allowances were +50 ms for the median and +100 ms for P95. The unfiltered original five pairs gave pooled P95 changes of +119 ms for Vox and +109 ms for Fish. Both engines met the allowances in the five pairs used for comparison. The original five include the power interruption. The low-power traces remain in the archive so they can be inspected separately. These results describe this Mac and these lines.

## Wall-clock queue with all seven installed engines

The fixture offered five lines at the station, eight at the junction and ten at the market. Each run used the production queue, real synthesis and a timed PCM consumer. The table shows the highest scene footprint of the worker and how many offered lines played. The separate native playback test below exercised the actual player. macOS speech services are measured separately from the helper.

| Backend | Peak in build 70 | Peak in build 71 | Station | Junction | Market | Market cast | Maximum waiting at market |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| macOS Milena (helper) | 0.009 GiB | 0.009 GiB | 5/5 | 8/8 | 7/10 | 4/4 | 5 |
| Kokoro | 0.296 GiB | 0.294 GiB | 5/5 | 8/8 | 7/10 | 4/4 | 5 |
| Silero | 0.925 GiB | 0.930 GiB | 5/5 | 8/8 | 6/10 | 4/4 | 5 |
| VoiceDesign 1.7B | 3.283 GiB | 3.283 GiB | 5/5 | 7/8 | 6/10 | 4/4 | 7 |
| Qwen Base 0.6B | 4.958 GiB | 4.965 GiB | 5/5 | 8/8 | 6/10 | 4/4 | 6 |
| Fish S2 Pro | 19.986 GiB | 9.267 GiB | 5/5 | 6/8 | 5/10 | 4/4 | 7 |
| VoxCPM2 | 23.540 GiB | 4.025 GiB | 5/5 | 6/8 | 6/10 | 4/4 | 7 |

Across the seven engines, the queues completed 129 of 161 offered lines. Every engine kept the four market cast lines.

## Other voice engines

VoiceDesign kept its normal allocator settings. In the diagnostic comparison a 512 MiB reserve saved 0.12 GiB at peak and increased total synthesis time from 18.8 to 24.3 seconds over 23 lines. Qwen Base also keeps its normal allocator settings. With matched test seeds, the stock, 512 MiB and 1 GiB policies peaked at 5.32, 3.79 and 4.13 GiB. In those single runs their median time to first PCM was 220, 244 and 229 ms, and total generation took 14.2, 15.8 and 18.2 seconds. All 23 recordings matched across the three configurations. The 1 GiB diagnostic was taken after reconnecting AC and its latencies are not a controlled same-power comparison. Both Qwen engines still get the new on-demand startup and idle unloading. Silero, Kokoro and macOS speech use different runtimes. No imported Piper voice was installed on this Mac. Piper asset and selection tests ran, but its real footprint was not measured.

## Playback in the app

Two runs sent the 5 station, 8 junction and 10 market cues through the production Reader, game queue, disk writer and muted Mac audio player. The input was already recognized subtitle text. The installed Silero pack synthesized live speech. Normal playback and confirmed critical-pressure playback from the resulting cache each finished 5/5, 8/8 and 6/10 in both languages. Both market runs kept all four cast lines. Four background lines were omitted by the existing queue policy. We prepared those four recordings separately to check every cache entry. All 46 individual replays (23 per language) reached player completion at the expected PCM duration, with zero additional worker launches.

| From recognized frame arrival to first scheduled audio buffer | Russian median / P95 | English median / P95 | Completed per language |
| --- | ---: | ---: | ---: |
| Normal game queue, live synthesis | 2,091 / 4,497 ms | 2,010 / 4,133 ms | 19 |
| Same queue, saved audio during critical pressure | 1,617 / 4,340 ms | 1,533 / 3,932 ms | 19 |
| Saved audio played individually during critical pressure | 14 / 18 ms | 9 / 17 ms | 23 |

These times include waits behind previous dialogue. For example, the median queued Russian cache hit spent 1,611 ms waiting its turn, 1 ms getting its first audio and 4 ms scheduling it. Individual stage medians need not sum to the median of the totals. The logger truncates four component times to integer milliseconds, introducing less than 4 ms of rounding per line. This measures delivery to the player, not acoustic output or screen capture delay. The critical signal was injected into the production policy. We did not induce machine-wide memory exhaustion.

A separate test paced the installed Silero worker through a real idle minute. The process exited after **60.010 s** and a subsequent cold start generated 48,600 bytes again. The final wall deadline was tested while awake. Input arriving before expiry, a stale callback after a new request, independent backend deadlines, warning cleanup, pressure before first audio, cancellation during file publication, manual preparation and recovery are also covered by targeted tests.

## Concurrent workers, Stop and old recordings

In an isolated game profile, the ReaderCore test host used 10.80 MiB before speech. The host plus Silero occupied 928.03 MiB after its first line. With Silero and the native speech helper resident together, the simultaneous reading was 937.27 MiB. The largest simultaneous sample was 937.30 MiB. After **Stop**, both worker PIDs exited and the host alone measured 14.20 MiB. Playing both files again kept the workers unloaded. Four macOS speech services were already resident and accounted for a separate 22.17 MiB at both the baseline and the two-worker sample. The benchmark host does not include a running game's memory or the full reader window.

The candidate loaded a private copy of the real build 70 workspace, including both profile IDs, the active profile and its two voice selections. An English recording and a Russian manually preferred take played through the native player under critical pressure. The Russian subtitle also resolved to its manual take through the live queue and became available for Replay. Both file hashes remained unchanged and no Qwen worker launched. Original profiles and recordings were only read. Separate cache-key tests covered old Russian and English Vox and Russian Fish audio.

## Regression checks and installer

All 24 native unit suites, six standard native integrations and the optional bilingual scene playback check passed. The library window test covered profile deletion, voice settings, recording controls and import in both interface languages. Its fixture waits for the old macOS settings sheet to detach before reusing the host window. All 28 Python tests passed. The mounted installer passed the image checksum and deep strict code signature checks and its app matched the local bundle. The app reports 1.5.1 (71). The DMG SHA-256 is `b332f47ba5ff1d0a7de4d27a3c530ad87f87ec6585054ced4aea6dbd66d6024f`.

## Evidence

The [build 70 measurements](voice-memory-queues.md) include the original queue and allocator diagnostics. The [benchmark instructions](../../Tools/voice-benchmark/README.md) explain how to repeat the tests. The [build comparison data](voice-memory-build71-data.json.gz) include per-line PCM checksums where captured, first-buffer times, footprints, cold startup, queue decisions and English and Russian player traces. No personal dialogue files or settings are included.
