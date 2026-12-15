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
    "Native Russian woman. Warm low-middle speaking register, a little texture, dry close microphone. "
    "Understated contemporary crime drama. "
)
QWEN_DESIGN_VOICES = {
    "qwen_design_ru": QWEN_DESIGN_VOICE,
    "qwen_design_male_ru": (
        "Native Russian man in his thirties. A warm, lightly grainy baritone with clear consonants. "
        "Dry close microphone. Understated contemporary crime drama. "
    ),
    "qwen_design_en": (
        "American English woman. Warm low-middle speaking register, a little texture, dry close microphone. "
        "Understated contemporary crime drama. "
    ),
    "qwen_design_male_en": (
        "American English man in his thirties. A warm, lightly grainy baritone with clear consonants. "
        "Dry close microphone. Understated contemporary crime drama. "
    ),
}
DESIGN_WORD_STRESS = {
    "машины": "маши́ны", "укрытие": "укры́тие", "папин": "па́пин",
    "полгода": "полго́да", "помоги": "помоги́", "зеркале": "зе́ркале",
    "руками": "рука́ми", "пешком": "пешко́м",
}
DESIGN_STRESS_PHRASES = {
    "руками": ("держат двери руками", "де́ржат две́ри рука́ми"),
    "пешком": ("я пешком", "я пешко́м"),
}
DESIGN_PREPOSITIONS = {"у", "в", "к", "из", "на", "от", "до", "без", "для", "с", "за", "под", "по"}
# A shouted greeting or a story about a chase is still ordinary conversation.
# Match calls addressed to another character at the start of a clause.
DESIGN_CLAUSE = r'(?:^|[.!?…:])\s*[«“"—–-]?\s*'
DESIGN_URGENT = re.compile(
    DESIGN_CLAUSE
    + r'(?:(?:беги(?:те)?|стой(?:те)?|назад|на пол|сзади|слева|справа|снайпер|граната)'
    + r'(?=\s*[,!.?…»”"]|\s*$)'
    + r'|(?:руки вверх|стоять|стой(?:те)? на месте|не двигаться|ни с места|не сопротивляй(?:ся|тесь))'
    + r'(?=\s*(?:[!.…»”"]|$))'
    + r'|(?:беги(?:те)? (?:к машине|в укрытие|отсюда)|в укрытие|быстро назад|пригнись|ложись|укройся|спасайся|берегись'
    + r'|прикрой(?:те)? меня|по (?:нам|мне) стреляют|под огн[её]м)\b)',
    re.IGNORECASE,
)
DESIGN_QUIET = re.compile(
    DESIGN_CLAUSE + r'(?:тихо(?=\s*[,!.?…]|$)|(?:слышишь|слышите) шаги\b|ни звука\b)',
    re.IGNORECASE,
)
DESIGN_WARM = re.compile(
    DESIGN_CLAUSE + r'(?:спасибо\b|(?:вс[её][, ]+)?(?:мы )?оторвались\b|пронесло\b'
    + r'|я (?:рядом|с тобой)(?=\s*[,!.?…»”"]|$)|ты в безопасности\b|вс[её] позади\b)',
    re.IGNORECASE,
)
DESIGN_SPEAKER = re.compile(r'^\s*(?:[—–-]\s*)?([\w-]+(?: [\w-]+){0,2}):\s*')
# A request to wait can be everyday dialogue. Look for what the speaker is
# trying to prevent, or an explicit appeal to the person leaving or holding them.
PLEA_WAIT = r'(?:(?:подожди|погоди|постой|стой)(?:те)?|послушай(?:те)? меня)'
PLEA_PERSONAL = (
    r'(?:(?:от)?пусти(?:те)? меня|не уходи(?:те)?'
    r'|не (?:оставляй|бросай)(?:те)? меня(?: здесь| одного| одну)?)'
)
PLEA_DISTRESS = r'(?:(?:ты (?:же )?не понимаешь|вы (?:же )?не понимаете)(?: меня)?|мне страшно|я боюсь)'
PLEA_RETURN = (
    r'(?:мне (?:нужно|надо)|я (?:должен|должна)) (?:вернуться|обратно|назад)'
    r'(?: (?:туда|домой|(?:за|к|ко|в|на) [а-яё-]+(?: [а-яё-]+)?))?'
)
PLEA_BEG = r'(?:(?:я )?(?:умоляю|прошу)(?: тебя| вас)?|я (?:тебя|вас) (?:умоляю|прошу))'
DESIGN_PLEA = re.compile(
    rf'(?:нет )?(?:(?:пожалуйста )?(?:{PLEA_WAIT}|{PLEA_PERSONAL}) {PLEA_DISTRESS}(?: {PLEA_RETURN})?'
    rf'|(?:{PLEA_PERSONAL}|(?:от)?пусти(?:те)?|{PLEA_DISTRESS}) {PLEA_RETURN}'
    rf'|{PLEA_RETURN} {PLEA_DISTRESS}(?: {PLEA_RETURN})?'
    rf'|(?:пожалуйста|{PLEA_BEG}|{PLEA_DISTRESS}) {PLEA_PERSONAL}'
    rf'|{PLEA_PERSONAL} (?:пожалуйста|{PLEA_BEG})'
    rf'|(?P<personal>{PLEA_PERSONAL}) (?P=personal)'
    rf'|(?P<wait>{PLEA_WAIT}) (?:нет )?я сказала? (?P=wait)'
    rf'|{PLEA_BEG} {PLEA_WAIT}|{PLEA_WAIT} {PLEA_BEG})',
    re.IGNORECASE,
)
DESIGN_TWO_THOUGHTS = re.compile(r'([^.!?…:]+)[.!?…]+\s*([А-Яа-яЁё][^.!?…:]*)[.!…]*')
DESIGN_REASSURANCE = re.compile(
    r'(?:это (?:я|мы)|свои|мы свои|не бой(?:ся|тесь)|я (?:рядом|с тобой)|'
    r'(?:ты|вы) в безопасности|вс[её] (?:хорошо|позади|обошлось))', re.IGNORECASE,
)
DESIGN_LISTEN = re.compile(r'(?:слышишь|слышите|слышал[аи]?)(?: (?:это|шаги))?', re.IGNORECASE)
DESIGN_FOLLOWUP = re.compile(
    r'(?:к машине|сюда|туда|за мной|за мной сюда|заходим|уходим|пошли|впер[её]д|'
    r'держись рядом|через (?:двор|дверь)|за угол|к выходу|в машину)',
    re.IGNORECASE,
)
QWEN_DESIGN_DIRECTIONS = {
    "calm": "Speak to your partner in one easy breath. Matter-of-fact and familiar.",
    "quiet": "A hushed but fully voiced warning. Speak clearly to your partner in one short breath.",
    "tense": (
        "Give a quiet warning to someone close enough to hear you. Keep the voice steady "
        "and connect the words directly."
    ),
    "sharp": "You know exactly what to do. Give the command in one steady breath, with clear diction and one firm stress.",
    "pleading": (
        "Catch the listener before they leave. Fear pulls your voice a little higher. "
        "Connect the appeal and the reason on one clear breath."
    ),
    "urgent_warning": (
        "Warn a friend who is about to do something dangerous. Blurt the words out naturally in one breath."
    ),
    "reassure": (
        "A quick call to stop a friend, then a soft, familiar reassurance. Keep the two thoughts close together."
    ),
    "raise_alarm": "You hear something. A quick check with your partner turns straight into a firm warning.",
    "question": "Ask your partner directly. Give the important word a light lift, then listen for the answer.",
    "focused": "Give your partner a short, decisive direction. Stay composed and speak at conversational volume.",
    "warm": "Back at ease with your partner. A short, warm line, clearly voiced.",
}


def qwen_delivery(text):
    if QWEN_SHARP.search(text):
        return "sharp"
    if QWEN_TENSE.search(text):
        return "tense"
    return "calm"


def design_dialogue(text):
    speaker = DESIGN_SPEAKER.match(text)
    words = text[speaker.end():] if speaker else text
    return (speaker[1].casefold() if speaker else None), words.strip(' \t\n«»“”"—–-')


def is_plea(words):
    # OCR may drop punctuation. Keep interior dialogue dashes, labels and
    # question marks so two speakers or a genuine question cannot form a plea.
    words = words.replace("?!", "!").replace("!?", "!")
    return DESIGN_PLEA.fullmatch(re.sub(r'[\s.,;!…]+', ' ', words).strip()) is not None


def delivery_turn(words):
    # A new speaker label or dialogue dash between sentences ends a performance.
    pair = DESIGN_TWO_THOUGHTS.fullmatch(words)
    if not pair:
        return None
    first, second = (part.strip() for part in pair.groups())
    if DESIGN_REASSURANCE.fullmatch(second) and (
        DESIGN_URGENT.match(first) or DESIGN_QUIET.match(first) or QWEN_TENSE.search(first)
    ):
        return "reassure"
    if DESIGN_URGENT.fullmatch(second) and (DESIGN_QUIET.match(first) or DESIGN_LISTEN.fullmatch(first)):
        return "raise_alarm"
    return None


def qwen_design_delivery(text):
    _, words = design_dialogue(text)
    turn = delivery_turn(words)
    if turn:
        return turn
    if is_plea(words):
        return "pleading"
    if DESIGN_URGENT.search(text):
        # A call followed by more dialogue needs a connected reading across the sentence break.
        if re.search(r'[.!?…][»”"]*\s+[«“"—–-]?\s*[А-Яа-яЁё]', text):
            return "urgent_warning"
        return "sharp"
    if DESIGN_QUIET.search(text):
        return "quiet"
    if QWEN_TENSE.search(text):
        return "tense"
    if text.rstrip(' \t»”"').endswith(("?", "?!", "!?")):
        return "question"
    if DESIGN_WARM.search(text):
        return "warm"
    return "calm"


def scene_delivery(text, previous):
    delivery = qwen_design_delivery(text)
    if not previous:
        return delivery
    current_name, words = design_dialogue(text)
    last_name, last_line = design_dialogue(previous)
    new_dialogue_dash = current_name is None and text.lstrip(' \t\n«“"').startswith(('—', '–', '-'))
    if current_name != last_name or new_dialogue_dash:
        return delivery
    if is_plea(f"{last_line} {words}"):
        return "pleading"
    if delivery != "calm" or not DESIGN_FOLLOWUP.fullmatch(words.strip(' \t\n«»“”"—–-!.,…')):
        return delivery
    if DESIGN_WARM.search(last_line):
        return delivery
    if qwen_design_delivery(last_line) in ("sharp", "urgent_warning", "tense", "raise_alarm"):
        return "focused"
    return delivery


def setup_tera(runtime):
    # The installer pins and verifies the upstream runtime and all local weights.
    sys.path.insert(0, str(runtime))
    import teratts

    model = teratts.load_model(runtime, threads=4)

    def synthesize(text, speaker):
        style = speaker.removeprefix("tera_")
        if style not in ("ru_f1", "ru_f2", "ru_m1", "ru_m5"):
            raise ValueError("Unknown TeraTTSv2 voice")
        text = text.replace("<", " ").replace(">", " ")
        for chunk in teratts.generate_speech_stream(model, f"<ru>{text}</ru>", style):
            yield chunk, teratts.SAMPLE_RATE

    return synthesize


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


def english_design_delivery(text):
    _, words = design_dialogue(text)
    clauses = [part.strip().casefold() for part in re.split(r"[.!?…]+", words) if part.strip()]
    if any(part in {"run", "get down", "take cover", "look out", "watch out", "duck"} for part in clauses):
        return "urgent_warning" if len(clauses) > 1 else "sharp"
    if clauses and clauses[0] in {"quiet", "keep your voice down", "stay quiet", "shh"}:
        return "quiet"
    if words.endswith("?"):
        return "question"
    return "calm"


def with_voice_direction(instruction, voice_direction):
    note = voice_direction.strip() if isinstance(voice_direction, str) else ""
    return f"{instruction.rstrip()} Voice direction: {note}" if note else instruction


def qwen_design_instruction(text, delivery, speaker="qwen_design_ru", voice_direction=None):
    instruction = QWEN_DESIGN_VOICES[speaker] + QWEN_DESIGN_DIRECTIONS[delivery]
    instruction = with_voice_direction(instruction, voice_direction)
    if speaker.endswith("_en"):
        return instruction
    cues = {}
    phrase_readings = {}
    # Keep pronunciation examples inside one clause. A combining accent belongs to its word.
    for clause in re.findall(r"[\w\u0301]+(?:\s+[\w\u0301]+)*", text):
        words = clause.split()
        joined = " " + " ".join(words).lower() + " "
        for word, (phrase, marked) in DESIGN_STRESS_PHRASES.items():
            if f" {phrase} " in joined:
                phrase_readings[word] = marked
        for i, token in enumerate(words):
            word = token.lower()
            # Capitalized «Машины» can mean “Masha's”.
            if token == "Машины" or word not in DESIGN_WORD_STRESS or word in cues:
                continue
            cue = DESIGN_WORD_STRESS[word]
            if i and words[i - 1].lower() in DESIGN_PREPOSITIONS:
                cue = f"{words[i - 1].lower()} {cue}"
            elif i + 1 < len(words) and words[i + 1].lower() not in DESIGN_WORD_STRESS:
                cue = f"{cue} {words[i + 1].lower()}"
            cues[word] = cue
    if not cues:
        return instruction
    cues.update(phrase_readings)
    if len(cues) > 2:
        # A separate cue keeps Qwen from drawing stress onto the ending in a long line.
        mirror = cues.pop("зеркале", None)
        instruction += f" Russian pronunciation: {', '.join(cues.values())}."
        if mirror:
            instruction += " In зе́ркале keep the ending unstressed."
        return instruction
    readings = ", ".join(phrase_readings.get(word, marked)
                         for word, marked in DESIGN_WORD_STRESS.items() if word in cues)
    if delivery == "calm" and "укрытие" in cues:
        return f"{instruction} Russian pronunciation: {readings}."
    return f"{instruction} Preserve the usual lexical stress in {readings}."


def setup_qwen_design(runtime):
    import mlx.core as mx
    from mlx_audio.tts.utils import load_model

    model = load_model(str(runtime / "model"))

    def synthesize(text, speaker, delivery="calm", voice_direction=None):
        instruction = qwen_design_instruction(text, delivery, speaker, voice_direction)
        # A focused follow-up stays close to dialogue level even as the actor projects more.
        gain = {"sharp": 0.8, "urgent_warning": 0.8, "pleading": 0.8, "focused": 0.71,
                "reassure": 0.8, "raise_alarm": 0.8}.get(delivery, 1.0)
        # VoiceDesign emits about 12.5 audio tokens per second. Its default allows several
        # minutes of audio when a short line fails to end. Leave headroom for longer lines.
        max_tokens = max(75, 20 + 3 * len(text) // 2)
        mx.random.seed(42)
        for result in model.generate(
            text=text, lang_code="english" if speaker.endswith("_en") else "russian", instruct=instruction,
            stream=True, streaming_interval=0.32, temperature=0.65, max_tokens=max_tokens, verbose=False,
        ):
            yield result.audio * gain, result.sample_rate

    return synthesize


def fish_dialogue(text, english):
    classify = english_design_delivery if english else qwen_design_delivery
    phrases = re.split(r"(?<=[.!?…])\s+", text.strip())
    previous = None
    for i, phrase in enumerate(phrases):
        urgent = classify(phrase) in {"sharp", "urgent_warning", "raise_alarm"}
        if phrase.endswith("!"):
            urgent = urgent or phrase.casefold() in {"wait!", "stop!", "стой!"} or previous is True
        if urgent != previous:
            direction = "startled, suddenly urgent" if urgent else "calm, speaking quietly to a friend"
            phrases[i] = f"[{direction}] {phrase}"
        previous = urgent
    return " ".join(phrases)


def setup_fish(runtime):
    import mlx.core as mx
    from mlx_audio.tts.utils import load_model
    from mlx_audio.utils import load_audio

    model = load_model(str(runtime / "model"))
    resources = Path(__file__).resolve().parent
    transcript = (resources / "fish-reference.txt").read_text().strip()
    references = {
        gender: load_audio(str(resources / f"fish-{gender}-ref.wav"), sample_rate=model.sample_rate)
        for gender in ("female", "male")
    }

    def synthesize(text, speaker):
        _, gender, language = speaker.split("_")
        mx.random.seed(42)
        for result in model.generate(
            text=fish_dialogue(text, language == "en"), ref_audio=references[gender], ref_text=transcript,
            stream=True, streaming_interval=0.4, verbose=False, max_tokens=max(120, 4 * len(text)),
        ):
            yield result.audio, result.sample_rate

    return synthesize


def setup_voxcpm2(runtime):
    import mlx.core as mx
    from mlx_audio.tts.utils import load_model

    model = load_model(str(runtime / "model"))
    resources = Path(__file__).resolve().parent
    russian_directions = {
        "voxcpm2_female_ru": (
            "Женщина около тридцати лет, тёплый голос среднего регистра. "
            "Тёплая, живая разговорная речь. Произносит слова разборчиво, в умеренном темпе."
        ),
        "voxcpm2_male_ru": (
            "Native Russian man in his thirties, warm lightly rough baritone, "
            "speaking quietly and intimately to a friend, natural contemporary dialogue."
        ),
    }
    english_references = {
        "voxcpm2_female_en": resources / "voxcpm2-female-ref.wav",
        "voxcpm2_male_en": resources / "voxcpm2-male-ref.wav",
    }

    def synthesize(text, speaker, voice_direction=None):
        reference = None
        if speaker in russian_directions:
            direction = russian_directions[speaker]
        else:
            reference = str(english_references[speaker])
            direction = (
                "A relaxed, unhurried conversation. Take a small breath between thoughts, "
                "and let the last sentence land softly."
            )
        mx.random.seed(42)
        for result in model.generate(
            text=text, ref_audio=reference, instruct=with_voice_direction(direction, voice_direction),
            max_tokens=max(96, 3 * len(text)),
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


def pcm_chunks(chunks, backend):
    import numpy as np

    for audio, rate in chunks:
        if backend not in ("piper", "voxcpm2", "fish-s2-pro", "terattsv2") and rate != SAMPLE_RATE:
            raise ValueError(f"Unexpected sample rate: {rate}")
        pcm = (np.clip(np.asarray(audio), -1, 1) * 32767).round().astype("<i2")
        if pcm.size:
            yield pcm.tobytes(), int(rate)


def trim_design_lead_in(chunks):
    # VoiceDesign streams 320 ms at a time. Only look into a second packet when
    # the entire first one is near digital silence. Keep 50 ms ahead of the onset.
    chunks = iter(chunks)
    buffered = b""
    for pcm, rate in chunks:
        prefix = buffered + pcm
        samples = memoryview(prefix).cast("h")  # mono little-endian PCM on macOS
        onset = next((i for i, sample in enumerate(samples) if abs(sample) > 8), None)
        if onset is None and not buffered:
            buffered = pcm
            continue
        if onset is not None and onset >= rate * 120 // 1000:
            prefix = prefix[2 * (onset - rate * 50 // 1000):]
        yield prefix, rate
        yield from chunks
        return
    if buffered:
        yield buffered, SAMPLE_RATE


def shorten_pauses(packets, compact=False):
    # Work in 10 ms frames. Keep both edges of a pause so word endings and
    # soft consonant onsets survive the cut, including across packet boundaries.
    frame_bytes = 2 * SAMPLE_RATE // 100
    edge_bytes = (1 if compact else 4) * frame_bytes
    carry = b""
    tail = bytearray()
    quiet_bytes = 0
    speech_peak = 0
    compact_floor = 16
    for pcm, rate in packets:
        data = carry + pcm
        end = len(data) - len(data) % frame_bytes
        carry = data[end:]
        output = bytearray()
        for offset in range(0, end, frame_bytes):
            frame = data[offset:offset + frame_bytes]
            samples = memoryview(frame).cast("h")
            peak = max(max(samples), -min(samples))
            if compact:
                # Track the actor's level. Before the first word only trim near-silence.
                quiet = peak <= compact_floor
            else:
                quiet = speech_peak >= 512 and peak <= min(128, speech_peak // 100)
            if quiet:
                if quiet_bytes < edge_bytes and (speech_peak or not compact):
                    output.extend(frame)
                else:
                    tail.extend(frame)
                    # In game dialogue keep one extra 10 ms frame before the next word.
                    keep = edge_bytes + frame_bytes if compact and speech_peak else edge_bytes
                    del tail[:-keep]
                quiet_bytes += frame_bytes
            else:
                output.extend(tail)
                tail.clear()
                quiet_bytes = 0
                if peak > speech_peak:
                    speech_peak = peak
                    compact_floor = max(16, min(240, peak // 64))
                output.extend(frame)
        if output:
            yield bytes(output), rate
    # During play keep only the edge nearest speech at the end of a subtitle.
    # A partial final frame may still contain the onset of a quiet consonant.
    if compact and speech_peak and (not carry or
            max(map(abs, memoryview(carry).cast("h"))) <= compact_floor):
        tail.clear()
        if quiet_bytes >= edge_bytes:
            carry = b""
    if tail or carry:
        yield bytes(tail) + carry, SAMPLE_RATE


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
    # Libraries may log to stdout. Keep the subprocess protocol separate.
    protocol = sys.stdout

    def send(message):
        print(json.dumps(message, separators=(",", ":")), file=protocol, flush=True)

    with redirect_stdout(sys.stderr):
        if backend == "terattsv2":
            synthesize = setup_tera(runtime)
            warmup = ("Всё готово.", "tera_ru_f1")
        elif backend == "kokoro":
            synthesize = setup_kokoro(runtime)
            warmup = ("Ready to play.", "af_heart")
        elif backend == "qwen":
            synthesize = setup_qwen(runtime)
            warmup = ("Всё готово.", "qwen_ru")
        elif backend == "qwen-design":
            synthesize = setup_qwen_design(runtime)
            warmup = ("Всё готово.", "qwen_design_ru")
        elif backend == "voxcpm2":
            synthesize = setup_voxcpm2(runtime)
            warmup = ("Ready to play.", "voxcpm2_female_en")
        elif backend == "fish-s2-pro":
            synthesize = setup_fish(runtime)
            warmup = ("Готово.", "fish_female_ru")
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
                voice_direction = request.get("voiceDirection")
                if backend == "qwen-design":
                    speaker = request["speaker"]
                    delivery = english_design_delivery(text) if speaker.endswith("_en") else scene_delivery(text, request.get("previousDialogue"))
                    chunks = synthesize(text, speaker, delivery, voice_direction)
                    packets = pcm_chunks(chunks, backend)
                    if not request.get("compactPauses"):
                        packets = trim_design_lead_in(packets)
                        if delivery in ("raise_alarm", "reassure", "sharp", "urgent_warning",
                                        "pleading", "tense", "quiet", "focused"):
                            packets = shorten_pauses(packets)
                elif backend == "voxcpm2":
                    packets = pcm_chunks(synthesize(text, request["speaker"], voice_direction), backend)
                else:
                    packets = pcm_chunks(synthesize(text, request["speaker"]), backend)
                if request.get("compactPauses") and backend in ("qwen", "qwen-design"):
                    packets = shorten_pauses(packets, compact=True)
                for pcm, rate in packets:
                    send({"id": request_id, "pcm": base64.b64encode(pcm).decode("ascii"),
                          "finished": False, "sampleRate": rate})
                send({"id": request_id, "finished": True})
            except Exception as error:
                print(f"{backend} synthesis failed: {error}", file=sys.stderr)
                send({"id": request_id, "failed": True})


if __name__ == "__main__":
    os.environ["HF_HUB_OFFLINE"] = "1"
    directory = Path(sys.argv[1]).resolve()
    if sys.argv[2] == "delivery":
        # No model is loaded. A cached neutral reading can serve different scenes
        # whenever the same rules used by synthesis choose its ordinary delivery.
        request = json.load(sys.stdin)
        text = " ".join(request["text"].split())
        scene = scene_delivery(text, request.get("previousDialogue"))
        print("" if scene == qwen_design_delivery(text) else scene)
    elif sys.argv[2] == "design":
        design_reference(directory)
    elif sys.argv[2] == "check-piper":
        check_piper(directory, sys.argv[3])
    else:
        serve(directory, sys.argv[2])
