"""Serve the voices that follow a short reference clip: XTTS-v2, Russian F5-TTS and ESpeech.

These engines live outside experimental_worker.py because that file is part of the identity of
every recording made with the other packs.
"""
import base64
from contextlib import ExitStack, contextmanager, redirect_stdout
import json
import os
from pathlib import Path
import re
import sys
from types import ModuleType
from unittest.mock import patch

SAMPLE_RATE = 24000
VOICES = {
    "xtts-v2": ("xtts_female_ru", "xtts_male_ru"),
    "f5-tts-ru": ("f5_female_ru", "f5_male_ru"),
    "espeech": ("espeech_female_ru", "espeech_male_ru"),
}
# Bring the louder voices to about -23 LUFS, the level of the TeraTTSv2 voices.
LEVELS = {"xtts_female_ru": 0.52, "xtts_male_ru": 0.52, "espeech_female_ru": 0.65}
# XTTS-v2 cuts Russian off after about 180 characters. F5 returns a passage only when it is
# complete, so shorter passages start sooner and stay well inside the app's request timeout.
PASSAGE_LIMITS = {"xtts-v2": 180, "f5-tts-ru": 120, "espeech": 120}


def passages(text, limit):
    """Split at sentence ends, then at commas and spaces, and join short neighbours."""
    pieces = re.findall(r'[^.!?…]+(?:[.!?…]+["»”)]*)?|[.!?…]+', text)
    for separator in (r'(?<=[,;:—])\s+', r'\s+'):
        pieces = [part for piece in pieces
                  for part in (re.split(separator, piece.strip()) if len(piece.strip()) > limit else [piece])]
    pieces = [piece[i:i + limit] for piece in pieces for i in range(0, len(piece), limit)]
    result = []
    for piece in map(str.strip, pieces):
        if result and len(result[-1]) + 1 + len(piece) <= limit:
            result[-1] += " " + piece
        elif piece:
            result.append(piece)
    return [piece for piece in result if re.search(r'\w', piece)]


def without_final_period(text):
    # XTTS-v2 often reads a stray syllable after a closing Russian period.
    return text[:-1] if text.endswith(".") and not text.endswith("..") else text


def tidy(audio, lead):
    """F5 opens with up to 0.7 s of silence and can exceed full scale. Keep a short lead and avoid clipping."""
    import numpy as np

    peak = float(np.abs(audio).max(initial=0))
    if peak == 0:
        return audio
    onset = int(np.argmax(np.abs(audio) > 0.02 * peak))
    return audio[max(0, onset - int(lead * SAMPLE_RATE)):] * min(1, 0.97 / peak)


def spoken_numbers(text):
    from num2words import num2words

    return re.sub(r'\d{1,15}', lambda match: num2words(int(match.group()), lang="ru"), text)


def references():
    import soundfile
    import torch

    resources = Path(__file__).resolve().parent
    result = {}
    for gender in ("female", "male"):
        audio, rate = soundfile.read(resources / f"fish-{gender}-ref.wav", dtype="float32")
        result[gender] = torch.from_numpy(audio)[None], rate
    return result, (resources / "fish-reference.txt").read_text(encoding="utf-8").strip()


@contextmanager
def without_random_weights():
    """Skip random initialization. The strict checkpoint load replaces every weight anyway."""
    from torch.nn import init

    names = [name for name in vars(init) if name.endswith("_") and not name.startswith("_")]
    with ExitStack() as stack:
        for name in names:
            stack.enter_context(patch.object(init, name, lambda tensor, *args, **kwargs: tensor))
        yield


def setup_xtts(runtime):
    import torch
    import torchaudio
    from safetensors.torch import load_file
    from TTS.tts.configs.xtts_config import XttsConfig
    from TTS.tts.models.xtts import Xtts

    config = XttsConfig()
    config.load_json(str(runtime / "config.json"))
    with without_random_weights():
        model = Xtts(config)
        # The library rewrites its original checkpoint on first use. The installer already converted it.
        model.get_compatible_checkpoint_state_dict = load_file
        model.load_checkpoint(config, checkpoint_path=str(runtime / "model.safetensors"),
                              vocab_path=str(runtime / "vocab.json"), eval=True, strict=True)
    model.to("mps")
    voices = {}
    with torch.inference_mode():
        for gender, (audio, rate) in references()[0].items():
            audio = torchaudio.functional.resample(audio, rate, 22050).to("mps")
            voices[gender] = (
                model.get_gpt_cond_latents(audio, 22050, length=config.gpt_cond_len,
                                           chunk_length=config.gpt_cond_chunk_len),
                model.get_speaker_embedding(audio, 22050),
            )

    def synthesize(text, gender):
        for chunk in model.inference_stream(
            without_final_period(text), "ru", *voices[gender], temperature=config.temperature,
            length_penalty=config.length_penalty, repetition_penalty=config.repetition_penalty,
            top_k=config.top_k, top_p=config.top_p,
        ):
            yield chunk.detach().cpu().numpy().reshape(-1)

    return synthesize


def setup_f5(runtime):
    import torch

    # Inference never trains, so skip the trainer with its experiment-tracking dependencies.
    trainer = ModuleType("f5_tts.model.trainer")
    trainer.Trainer = None
    sys.modules[trainer.__name__] = trainer
    from f5_tts.infer import utils_infer
    from f5_tts.model import DiT

    sys.path.insert(0, str(runtime))
    from teratts_ruaccent import RUAccent

    accents = RUAccent(runtime / "ruaccent")
    model = utils_infer.load_model(
        DiT, dict(dim=1024, depth=22, heads=16, ff_mult=2, text_dim=512, conv_layers=4),
        str(runtime / "model.safetensors"), vocab_file=str(runtime / "vocab.txt"), device="mps",
    ).to(torch.float16)  # Four times faster than full precision on Apple GPUs.
    vocoder = utils_infer.load_vocoder(is_local=True, local_path=str(runtime / "vocos"), device="mps")
    clips, transcript = references()
    transcript = accents.process_all(transcript)

    def synthesize(text, gender):
        text = accents.process_all(spoken_numbers(text.replace("…", "...")))
        audio, rate, _ = next(utils_infer.infer_batch_process(
            clips[gender], transcript, [text], model, vocoder, progress=None, device="mps"))
        if rate != SAMPLE_RATE:
            raise ValueError(f"Unexpected sample rate: {rate}")
        yield audio

    return synthesize


def convert(folder, backend):
    """Keep only the weights used for speech, in a format that can't run code when it loads."""
    import torch
    from safetensors.torch import save_file

    if backend == "xtts-v2":
        from TTS.tts.models.xtts import _legacy_safe_globals

        with _legacy_safe_globals():
            weights = torch.load(folder / "model.pth", map_location="cpu", weights_only=True)["model"]
        unused = ("torch_mel_spectrogram_style_encoder", "torch_mel_spectrogram_dvae", "dvae")
        weights = {name: value for name, value in weights.items() if name.split(".")[0] not in unused}
    else:
        weights = torch.load(folder / "model.pt", map_location="cpu", weights_only=True)["ema_model_state_dict"]
    partial = folder / "model.safetensors.part"
    save_file({name: value.contiguous().clone() for name, value in weights.items()}, partial)
    partial.replace(folder / "model.safetensors")


def serve(runtime, backend):
    import numpy as np
    import torch

    # Libraries may log to stdout. Keep the subprocess protocol separate.
    protocol = sys.stdout

    def send(message):
        print(json.dumps(message, separators=(",", ":")), file=protocol, flush=True)

    with redirect_stdout(sys.stderr):
        synthesize = (setup_xtts if backend == "xtts-v2" else setup_f5)(runtime)
        for _ in synthesize("Всё готово.", "female"):
            pass
        send({"ready": True})
        for line in sys.stdin:
            request = json.loads(line)
            request_id = request["id"]
            try:
                if request["speaker"] not in VOICES[backend]:
                    raise ValueError(f"Unknown {backend} voice")
                gender = request["speaker"].split("_")[1]
                level = LEVELS.get(request["speaker"], 1)
                torch.manual_seed(42)
                for index, passage in enumerate(passages(" ".join(request["text"].split()), PASSAGE_LIMITS[backend])):
                    for audio in synthesize(passage, gender):
                        if backend != "xtts-v2":
                            audio = tidy(audio, 0.3 if index else 0.08)
                        pcm = (np.clip(audio * level, -1, 1) * 32767).round().astype("<i2").tobytes()
                        if pcm:
                            send({"id": request_id, "pcm": base64.b64encode(pcm).decode("ascii"),
                                  "finished": False, "sampleRate": SAMPLE_RATE})
                send({"id": request_id, "finished": True})
            except Exception as error:
                print(f"{backend} synthesis failed: {error}", file=sys.stderr)
                send({"id": request_id, "failed": True})


if __name__ == "__main__":
    os.environ["HF_HUB_OFFLINE"] = "1"
    directory, engine = Path(sys.argv[1]).resolve(), sys.argv[2]
    if engine not in VOICES:
        raise SystemExit(f"Unknown voice backend: {engine}")
    if sys.argv[3:] == ["convert"]:
        convert(directory, engine)
    else:
        serve(directory, engine)
