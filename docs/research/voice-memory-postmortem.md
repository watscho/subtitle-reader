# Voice memory and playback fixes in 1.5.2

## Reusable MLX buffers accumulated during dialogue

On a Mac with an M5 Pro and 48 GiB, the build 70 VoxCPM2 worker held 25.20 GiB after 23 lines. MLX reported 22.82 GiB of reusable buffers and 2.14 GiB of active storage. Clearing the unused buffers dropped the process to 2.38 GiB without reloading the model. Longer lines also need more active working memory.

Build 72 ships the policy verified in build 71. VoxCPM2 and Fish S2 Pro set a 512 MiB reserve for reusable MLX buffers before loading their weights. Their speech code, voice assets and cache keys are preserved. VoiceDesign had little memory improvement with this reserve and took longer to synthesize the fixture. Qwen Base also keeps its allocator settings pending a repeatable latency and memory trade-off.

## Voice workers stayed resident when no synthesis was needed

Build 70 preloaded selected voices and could keep workers resident after dialogue ended. The reader now looks for a matching recording first and starts a worker only for an uncached request. Each worker gets its own 60-second deadline after generation finishes. Cache playback leaves the deadline alone. A fresh request cancels the old deadline. **Stop** releases idle workers immediately. An unexpected low-battery sleep exposed that the original timer counted awake time. The final deadline includes time asleep and can fire when the Mac wakes.

## Critical pressure needed a safe way to interrupt speech

The reader now responds to a macOS warning by releasing idle workers and asking supported active workers to trim unused buffers at the next safe request boundary. At critical pressure it blocks new synthesis and checks again after 350 ms. If pressure remains critical, it skips the unfinished live line and releases its worker. Saved audio continues to play. Manual preparation can resume after recovery, and completed recordings survive. The disk writer publishes complete recordings atomically and discards cancelled partial audio.

## Verification

VoxCPM2 peaked at 3.87 GiB across 69 lines, down from 27.16 GiB, with all 69 PCM recordings matching the baseline. Fish S2 Pro peaked at 9.29 GiB over 23 lines, down from 20.13 GiB. All seven installed engines kept the four cast lines in the busiest scene. The real player also replayed 46 cached lines in English and Russian without launching a worker during simulated critical pressure. The old-profile check preserved voice assignments and a manually preferred recording. These measurements cover synthesis workers and playback on the test Mac. The tests injected the pressure signal and did not measure game frame rate. [Full results, latency and raw data](voice-memory-build71.md)
