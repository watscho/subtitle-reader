import array
import base64
import json
import sys

import torch


SAMPLE_RATE = 24000
VOICES = {
    "ru": (("kseniya", "xenia"), "Всё готово."),
    "en": (("en_0", "en_1"), "Ready to play."),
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
    model_path, language = sys.argv[1:]
    speakers, warmup = VOICES[language]
    model = torch.package.PackageImporter(model_path).load_pickle("tts_models", "model")
    model.to(torch.device("cpu"))
    synthesize(model, warmup, speakers[0], language)
    send({"ready": True})

    for line in sys.stdin:
        request = json.loads(line)
        try:
            if request["speaker"] not in speakers:
                raise ValueError("Unknown voice")
            audio = synthesize(model, request["text"], request["speaker"], language)
            send({"id": request["id"], "pcm": audio})
        except Exception:
            send({"id": request["id"], "failed": True})


if __name__ == "__main__":
    main()
