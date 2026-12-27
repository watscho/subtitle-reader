# Third-party notices

## Speech models

The 27 short WAV previews in [Voice/VoiceSamples](../Voice/VoiceSamples/) were synthesized locally with the corresponding packs described here. Eight use the Silero Team models listed below. The Silero pack downloads the original, unmodified **Silero Team** speech models under [Creative Commons Attribution–NonCommercial–ShareAlike 4.0](Silero.txt).

| Model | Upstream speakers used by the app | Original download |
| --- | --- | --- |
| `v5_6_ru` | `kseniya`, `xenia`, `aidar`, `eugene` | [Russian model](https://models.silero.ai/models/tts/ru/v5_6_ru.pt) |
| `v3_en` | `en_0`, `en_1`, `en_18`, `en_2` | [English model](https://models.silero.ai/models/tts/en/v3_en.pt) |

[Upstream project and attribution](https://github.com/snakers4/silero-models) · [Upstream license](https://github.com/snakers4/silero-models/blob/master/LICENSE)

## Optional voice packs

- [TeraTTSv2 by TeraSpace](https://huggingface.co/TeraSpace/TeraTTSv2) provides the four Russian TeraTTSv2 previews. The optional pack downloads the distilled ONNX model, Russian stress dictionaries and runtime, [model license](https://huggingface.co/TeraSpace/TeraTTSv2/blob/main/LICENSE), [Open RAIL-M license](https://huggingface.co/TeraSpace/TeraTTSv2/blob/main/LICENSE-OPENRAIL) and RUAccent notice into the `terattsv2` folder.
- Kokoro uses [Hexgrad's Apache 2.0 weights](https://huggingface.co/hexgrad/Kokoro-82M) with the [MIT-licensed Kokoro ONNX runtime wrapper and model conversions](https://github.com/thewh1teagle/kokoro-onnx).
- The Russian Qwen voice uses [Apache 2.0 Qwen3-TTS Base weights](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-Base), an [MLX community conversion](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-0.6B-Base-8bit), and [MLX Audio](https://github.com/Neywa-Labs/mlx-audio). The app includes synthetic reference clips generated for Subtitle Reader with Qwen3-TTS.
- The VoiceDesign pack uses [Apache 2.0 Qwen3-TTS VoiceDesign weights](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign) via an [MLX community conversion](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-VoiceDesign-4bit) and MLX Audio.
- VoxCPM2 uses [OpenBMB's Apache 2.0 VoxCPM2 weights](https://huggingface.co/openbmb/VoxCPM2) via the [4-bit MLX conversion](https://huggingface.co/mlx-community/VoxCPM2-4bit). Subtitle Reader's bundled English reference clips were synthesized with Kokoro.
- Fish Audio S2 Pro uses [Fish Audio's S2 Pro weights](https://huggingface.co/fishaudio/s2-pro) via the [8-bit MLX conversion](https://huggingface.co/mlx-community/fish-audio-s2-pro-8bit). The Fish Audio Research License permits noncommercial use and requires a separate license for commercial use. Subtitle Reader's bundled Russian reference clips were synthesized with Silero.
- XTTS-v2 uses [Coqui's weights](https://huggingface.co/coqui/XTTS-v2) and [Coqui TTS](https://github.com/idiap/coqui-ai-TTS) (MPL 2.0). The [Coqui Public Model License](https://huggingface.co/coqui/XTTS-v2/blob/main/LICENSE.txt) allows only non-commercial use of the model and its output, including the two bundled previews. The pack keeps a copy of these terms.
- F5-TTS Russian uses [Misha24-10's fine-tuned weights](https://huggingface.co/Misha24-10/F5-TTS_RUSSIAN) under CC BY-NC 4.0, [F5-TTS](https://github.com/SWivid/F5-TTS) (MIT) and the [Vocos vocoder](https://huggingface.co/charactr/vocos-mel-24khz) (MIT). The two bundled previews are also limited to non-commercial use.
- ESpeech uses the [Apache 2.0 ESpeech RL-V2 weights](https://huggingface.co/ESpeech/ESpeech-TTS-1_RL-V2) with F5-TTS and Vocos.
- F5-TTS Russian and ESpeech mark stress with the RUAccent adaptation and models from the TeraTTSv2 repository. XTTS-v2, F5-TTS Russian and ESpeech follow the same Russian reference clips as Fish Audio, synthesized with Silero, so Silero's terms apply to those clips.
- Importing a local voice downloads [Piper 1.4.2](https://pypi.org/project/piper-tts/1.4.2/) from PyPI separately. [Piper's source and GPL-3.0 license are available upstream](https://github.com/OHF-Voice/piper1-gpl). Imported voice models have their own licenses from their providers.
- The optional installer downloads [uv](https://github.com/astral-sh/uv) (MIT or Apache 2.0) to set up an isolated [Python Build Standalone](https://github.com/astral-sh/python-build-standalone) interpreter for these packs.

Python dependency notices are in the downloaded environments under `~/Library/Application Support/Subtitle Reader/Voice Models/`.

## Character name data

The local name dictionary incorporates Russian and English given names from the [Faker 37.4.0 person providers](https://github.com/joke2k/faker/tree/v37.4.0/faker/providers/person). The packaged app includes the [Faker MIT notice](Faker.txt).

## Downloaded Silero runtime

| Component | Upstream source | Included notices |
| --- | --- | --- |
| CPython and native dependencies from Python Build Standalone | [CPython](https://github.com/python/cpython), [Python Build Standalone](https://github.com/astral-sh/python-build-standalone) | [Upstream CPython and dependency license texts](Python-Build-Standalone/) and the managed Python distribution |
| PyTorch and bundled native libraries | [PyTorch](https://github.com/pytorch/pytorch) | `torch-*.dist-info/licenses/`, including upstream third-party notices |
| PyTorch dependencies | [PyTorch on PyPI](https://pypi.org/project/torch/2.15.0/) | Each installed distribution's `.dist-info` and any vendored license directories |

The packaged app keeps these notices under `Contents/Resources/Licenses/`. Python wheel and vendored notices remain in the downloaded Silero environment's `site-packages` directory. The app calls Apple system frameworks including SwiftUI, AppKit, ScreenCaptureKit, Vision, AVFoundation, AudioToolbox, and Carbon supplied by macOS.
