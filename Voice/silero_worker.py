import array
import base64
import json
import sys
from pathlib import Path

import torch


SAMPLE_RATE = 24000
LANGUAGES = {
    "ru": ("v5_6_ru.pt", ("kseniya", "xenia", "aidar", "eugene"), "Всё готово."),
    "en": ("v3_en.pt", ("en_0", "en_1", "en_18", "en_2"), "Ready to play."),
}


def send(message):
    print(json.dumps(message, ensure_ascii=False, separators=(",", ":")), flush=True)


def synthesize(model, text, speaker, language):
    pronunciation = {"put_accent": True, "put_yo": True} if language == "ru" else {}
    with torch.inference_mode():
        samples = model.apply_tts(
            text=text,
            speaker=speaker,
            sample_rate=SAMPLE_RATE,
            **pronunciation,
        )
    pcm = array.array("h", (samples.clamp(-1, 1) * 32767).round().to(torch.int16).tolist())
    if sys.byteorder != "little":
        pcm.byteswap()
    return base64.b64encode(pcm.tobytes()).decode("ascii")


def main():
    torch.set_num_threads(2)
    runtime = Path(sys.argv[1])
    verify = sys.argv[2:] == ["--verify"]
    voices = {}
    for language, (filename, speakers, warmup) in LANGUAGES.items():
        model_path = runtime / filename
        if not model_path.is_file():
            if verify:
                raise FileNotFoundError(model_path)
            continue
        try:
            model = torch.package.PackageImporter(str(model_path)).load_pickle("tts_models", "model")
            model.to(torch.device("cpu"))
            synthesize(model, warmup, speakers[0], language)
        except Exception as error:
            if verify:
                raise
            print(f"Unable to load {filename}: {error}", file=sys.stderr)
            continue
        voices.update({speaker: (model, language) for speaker in speakers})
    if not voices:
        raise RuntimeError("No Silero models loaded")
    if verify:
        return
    send({"ready": True})

    for line in sys.stdin:
        request = json.loads(line)
        try:
            model, language = voices[request["speaker"]]
            audio = synthesize(model, request["text"], request["speaker"], language)
            send({"id": request["id"], "pcm": audio})
        except Exception:
            send({"id": request["id"], "failed": True})


if __name__ == "__main__":
    main()
