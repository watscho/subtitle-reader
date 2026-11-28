# Third-party notices

## Speech models

The disk image includes the original, unmodified **Silero Team** speech models under [Creative Commons Attribution–NonCommercial–ShareAlike 4.0](Silero.txt).

| Model | Voices available in the app | Original download |
| --- | --- | --- |
| `v5_6_ru` | Kseniya, Xenia, Aidar, Eugene | [Russian model](https://models.silero.ai/models/tts/ru/v5_6_ru.pt) |
| `v3_en` | Alex (`en_0`), Jamie (`en_1`), Emma (`en_18`), Ryan (`en_2`) | [English model](https://models.silero.ai/models/tts/en/v3_en.pt) |

The English names are labels used by Subtitle Reader for Silero's speaker IDs.

[Upstream project and attribution](https://github.com/snakers4/silero-models) · [Upstream license](https://github.com/snakers4/silero-models/blob/master/LICENSE)

## Bundled runtime

| Component | Upstream source | Included notices |
| --- | --- | --- |
| CPython and native dependencies from Python Build Standalone | [CPython](https://github.com/python/cpython), [Astral's 20260929 distribution](https://github.com/astral-sh/python-build-standalone/releases/tag/20260929) | [Upstream CPython and dependency license texts](Python-Build-Standalone/) |
| PyTorch and bundled native libraries | [PyTorch](https://github.com/pytorch/pytorch) | `torch-*.dist-info/licenses/`, including upstream third-party notices |
| Python packages | [pip](https://pypi.org/project/pip/), [filelock](https://pypi.org/project/filelock/), [fsspec](https://pypi.org/project/fsspec/), [Jinja2](https://pypi.org/project/Jinja2/), [MarkupSafe](https://pypi.org/project/MarkupSafe/), [mpmath](https://pypi.org/project/mpmath/), [NetworkX](https://pypi.org/project/networkx/), [setuptools](https://pypi.org/project/setuptools/), [SymPy](https://pypi.org/project/sympy/), [typing-extensions](https://pypi.org/project/typing-extensions/) | Each bundled distribution's `.dist-info` and any vendored license directories |

In the packaged app, this directory and the exact Python package inventory are under `Contents/Resources/Licenses/`. The original wheel and vendored notices remain under `Contents/Resources/Silero/venv/lib/python3.14/site-packages/`. The app calls Apple system frameworks including SwiftUI, AppKit, ScreenCaptureKit, Vision, AVFoundation, AudioToolbox, and Carbon supplied by macOS.
