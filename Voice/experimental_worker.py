import base64
from contextlib import redirect_stdout
import json
import os
from pathlib import Path
import re
import sys
from uuid import UUID

SAMPLE_RATE = 24000
REFERENCE_TEXT = "Если дорога свободна, поверни за угол и подожди меня у входа. Я скоро подойду."
VOICE_DIRECTION = (
    "Спокойный, тёплый женский голос. Носительница русского языка без акцента. "
    "Разговорная интонация, чёткая дикция и уверенный средний темп."
)
CLAUSE_START = r'(?:^|[.!?…])\s*[«“"—–-]?\s*'
QWEN_SHARP = re.compile(
    CLAUSE_START
    + r'(?:(?:беги(?:те)?|пригнись|ложись|укройся|спасайся|берегись|в укрытие)(?=\s*(?:[.!?…»”"]|$))'
    + r'|(?:беги(?:те)?|стой(?:те)?|назад|в укрытие|на пол|быстро назад)\b[^.!?…]*!)',
    re.IGNORECASE,
)
QWEN_TENSE = re.compile(
    CLAUSE_START + r'(?:тише|осторожно|не шуми(?:те)?)\b'
    + r'|\b(?:нас заметили|они (?:уже здесь|рядом|близко)|за нами (?:идут|следят)'
    + r'|(?:там|за дверью) кто[-‑–]то есть)\b',
    re.IGNORECASE,
)
QWEN_DESIGN_VOICE = (
    "A native Russian woman in her early thirties with a natural mid-low voice, clear everyday "
    "Russian pronunciation and a dry, close microphone. Grounded dialogue from an original suspense scene. "
)
QWEN_DESIGN_DIRECTIONS = {
    "calm": "Say it matter-of-factly to a friend at a conversational volume. Relaxed and understated.",
    "tense": "Say it quietly so someone nearby won't hear. Let restrained fear come through in a tight, breathy voice.",
    "sharp": "An immediate warning to a friend in danger. Hit the first word hard, then speak the rest with clipped urgency.",
}


def qwen_delivery(text):
    if QWEN_SHARP.search(text):
        return "sharp"
    if QWEN_TENSE.search(text):
        return "tense"
    return "calm"


def setup_kokoro(runtime):
    from kokoro_onnx import Kokoro
    from onnxruntime import InferenceSession, SessionOptions, disable_telemetry_events

    disable_telemetry_events()
    options = SessionOptions()
    options.intra_op_num_threads = 2
    options.inter_op_num_threads = 1
    session = InferenceSession(
        str(runtime / "kokoro-v1.0.int8.onnx"), sess_options=options, providers=["CPUExecutionProvider"]
    )
    model = Kokoro.from_session(session, str(runtime / "voices-v1.0.bin"))

    def synthesize(text, speaker):
        yield model.create(text, voice=speaker, speed=1.0, lang="en-us")

    return synthesize


def setup_qwen(runtime):
    from mlx_audio.tts.utils import load_model
    from mlx_audio.utils import load_audio

    model = load_model(str(runtime / "model"))
    def load_reference(base):
        audio = load_audio(str(base.with_suffix(".wav")), sample_rate=model.sample_rate)
        transcript = base.with_suffix(".txt").read_text(encoding="utf-8").strip()
        return audio, transcript

    # Keep added references with the worker so existing model packs can use them.
    resources = Path(__file__).resolve().parent
    references = {"calm": load_reference(runtime / "reference")}
    for delivery in ("tense", "sharp"):
        base = resources / f"qwen-reference-{delivery}"
        if base.with_suffix(".wav").is_file() and base.with_suffix(".txt").is_file():
            references[delivery] = load_reference(base)

    def synthesize(text, speaker):
        reference, transcript = references.get(qwen_delivery(text), references["calm"])
        for result in model.generate(
            text=text, lang_code="russian", ref_audio=reference, ref_text=transcript,
            stream=True, streaming_interval=0.32, temperature=0.65, verbose=False,
        ):
            yield result.audio, result.sample_rate

    return synthesize


def setup_qwen_design(runtime):
    import mlx.core as mx
    from mlx_audio.tts.utils import load_model

    model = load_model(str(runtime / "model"))

    def synthesize(text, speaker):
        instruction = QWEN_DESIGN_VOICE + QWEN_DESIGN_DIRECTIONS[qwen_delivery(text)]
        mx.random.seed(42)
        for result in model.generate(
            text=text, lang_code="russian", instruct=instruction,
            stream=True, streaming_interval=0.32, temperature=0.65, verbose=False,
        ):
            yield result.audio, result.sample_rate

    return synthesize


def load_piper(folder):
    from piper import PiperVoice

    return PiperVoice.load(folder / "model.onnx")


def setup_piper(runtime):
    loaded_id = None
    voice = None

    def synthesize(text, speaker):
        nonlocal loaded_id, voice
        identifier = str(UUID(speaker))
        if identifier != loaded_id:
            voice = load_piper(runtime / "voices" / identifier)
            loaded_id = identifier
        for chunk in voice.synthesize(text):
            yield chunk.audio_float_array, chunk.sample_rate

    return synthesize


def check_piper(folder, language):
    text = "Проверка голоса." if language == "ru" else "Testing the voice."
    voice = load_piper(folder)
    if not any(chunk.audio_int16_bytes for chunk in voice.synthesize(text)):
        raise ValueError("The model produced no audio")


def design_reference(runtime):
    from mlx_audio.tts.utils import load_model
    import mlx.core as mx
    from mlx_audio.audio_io import write
    import numpy as np

    mx.random.seed(42)
    model = load_model(str(runtime / "voice-design"))
    waves = list(model.generate(
        text=REFERENCE_TEXT, instruct=VOICE_DIRECTION, lang_code="russian", verbose=False,
    ))
    if not waves or any(wave.sample_rate != SAMPLE_RATE for wave in waves):
        raise RuntimeError("VoiceDesign did not return 24 kHz audio")
    samples = np.concatenate([np.asarray(wave.audio).reshape(-1) for wave in waves])
    write(str(runtime / "reference.wav"), samples, SAMPLE_RATE)
    (runtime / "reference.txt").write_text(REFERENCE_TEXT + "\n", encoding="utf-8")


def serve(runtime, backend):
    import numpy as np

    # Libraries may log to stdout. Keep the subprocess protocol separate.
    protocol = sys.stdout

    def send(message):
        print(json.dumps(message, separators=(",", ":")), file=protocol, flush=True)

    with redirect_stdout(sys.stderr):
        if backend == "kokoro":
            synthesize = setup_kokoro(runtime)
            warmup = ("Ready to play.", "af_heart")
        elif backend == "qwen":
            synthesize = setup_qwen(runtime)
            warmup = ("Всё готово.", "qwen_ru")
        elif backend == "qwen-design":
            synthesize = setup_qwen_design(runtime)
            warmup = ("Всё готово.", "qwen_design_ru")
        elif backend == "piper":
            synthesize = setup_piper(runtime)
            warmup = None
        else:
            raise ValueError(f"Unknown voice backend: {backend}")

        if warmup is not None:
            for _ in synthesize(*warmup):
                pass
        send({"ready": True})
        for line in sys.stdin:
            request = json.loads(line)
            request_id = request["id"]
            try:
                text = " ".join(request["text"].split())
                for audio, rate in synthesize(text, request["speaker"]):
                    if backend != "piper" and rate != SAMPLE_RATE:
                        raise ValueError(f"Unexpected sample rate: {rate}")
                    pcm = (np.clip(np.asarray(audio), -1, 1) * 32767).round().astype("<i2")
                    if pcm.size:
                        send({"id": request_id, "pcm": base64.b64encode(pcm.tobytes()).decode("ascii"),
                              "finished": False, "sampleRate": int(rate)})
                send({"id": request_id, "finished": True})
            except Exception as error:
                print(f"{backend} synthesis failed: {error}", file=sys.stderr)
                send({"id": request_id, "failed": True})


if __name__ == "__main__":
    os.environ["HF_HUB_OFFLINE"] = "1"
    directory = Path(sys.argv[1]).resolve()
    if sys.argv[2] == "design":
        design_reference(directory)
    elif sys.argv[2] == "check-piper":
        check_piper(directory, sys.argv[3])
    else:
        serve(directory, sys.argv[2])
