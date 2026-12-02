import unittest
from array import array
from pathlib import Path
from runpy import run_path


WORKER = Path(__file__).resolve().parents[1] / "Voice" / "experimental_worker.py"
worker = run_path(str(WORKER))
qwen_delivery = worker["qwen_delivery"]


class QwenDeliveryTests(unittest.TestCase):
    def test_explicit_commands_take_priority(self):
        for text in ("Беги!", "— БЕГИТЕ!", "Нас заметили. Беги!", "Стой! В укрытие!"):
            with self.subTest(text=text):
                self.assertEqual(qwen_delivery(text), "sharp")

    def test_warnings_and_signs_of_danger(self):
        for text in ("Тише… За дверью кто-то есть.", "Кажется, нас заметили.", "Они уже здесь."):
            with self.subTest(text=text):
                self.assertEqual(qwen_delivery(text), "tense")

    def test_dialogue_stays_calm(self):
        for text in ("Я подожду тебя у машины.", "Отлично!", "Беги за хлебом.", "Нас не заметили."):
            with self.subTest(text=text):
                self.assertEqual(qwen_delivery(text), "calm")


class VoiceDesignDeliveryTests(unittest.TestCase):
    def test_custom_direction_keeps_language_and_pronunciation(self):
        instruction = worker["qwen_design_instruction"]
        note = "  A little softer with clear consonants.  "
        result = instruction("В укрытие!", "sharp", "qwen_design_male_ru", note)
        self.assertIn("Native Russian", result)
        self.assertIn("A little softer with clear consonants.", result)
        self.assertIn("укры́тие", result)
        default = instruction("Meet me outside.", "calm", "qwen_design_en")
        self.assertEqual(default, instruction("Meet me outside.", "calm", "qwen_design_en", "  "))

    def test_english_delivery_and_voice_instructions(self):
        classify = worker["english_design_delivery"]
        for line, delivery in [("Jason: Get down!", "sharp"), ("Look out! A car!", "urgent_warning"),
                               ("Quiet. Listen.", "quiet"), ("Did you see her?", "question"),
                               ("I run every day.", "calm")]:
            self.assertEqual(classify(line), delivery)
        for speaker in ("qwen_design_en", "qwen_design_male_en"):
            direction = worker["qwen_design_instruction"]("The sign says укрытие.", "quiet", speaker)
            self.assertIn("American English", direction)
            self.assertNotIn("укры́тие", direction)

    def test_male_voice_keeps_delivery_and_pronunciation(self):
        instruction = worker["qwen_design_instruction"]
        line = "В укрытие!"
        male = instruction(line, "sharp", "qwen_design_male_ru")
        self.assertIn("baritone", male)
        self.assertNotEqual(male, instruction(line, "sharp"))
        self.assertIn(worker["QWEN_DESIGN_DIRECTIONS"]["sharp"], male)
        self.assertIn("укры́тие", male)

    def test_elevator_pronunciation(self):
        instruction = worker["qwen_design_instruction"]
        self.assertIn("де́ржат две́ри рука́ми", instruction("Смотри, они держат двери руками.", "calm"))
        self.assertIn("я пешко́м", instruction("Знаешь, в следующий раз я пешком.", "calm"))
        self.assertNotIn("я пешко́м", instruction("Это я. Пешком дойду.", "calm"))
        default = worker["QWEN_DESIGN_VOICE"] + worker["QWEN_DESIGN_DIRECTIONS"]["calm"]
        self.assertEqual(instruction("Жду у двери.", "calm"), default)

    def test_story_pronunciation_keeps_the_marked_words(self):
        instruction = worker["qwen_design_instruction"]
        line = "Папин пикап простоял полгода. Шнурок болтается на зеркале. Мы у машины. Помоги мне, ладно?"
        direction = instruction(line, "question")
        for reading in ("па́пин пикап", "полго́да", "зе́ркале", "у маши́ны", "помоги́ мне"):
            self.assertEqual(direction.count(reading), 1)
        self.assertNotIn("полго́да мы", direction)
        self.assertNotIn("маши́ны помоги", direction)
        default = worker["QWEN_DESIGN_VOICE"] + worker["QWEN_DESIGN_DIRECTIONS"]["calm"]
        self.assertEqual(instruction("Папины вещи. Помогите мне. Полго́да.", "calm"), default)

    def test_pronunciation_hints_are_scoped_to_the_spoken_word(self):
        instruction = worker["qwen_design_instruction"]
        calm = worker["QWEN_DESIGN_VOICE"] + worker["QWEN_DESIGN_DIRECTIONS"]["calm"]
        for line in ("Я подожду у машины.", "Две МАШИНЫ!"):
            self.assertIn("маши́ны", instruction(line, "calm"))
        for line in ("В укрытие!", "Укрытие за углом.", "В УКРЫТИЕ!"):
            self.assertIn("укры́тие", instruction(line, "sharp"))
        self.assertIn("зе́ркале", instruction("Шнурок на зеркале.", "calm"))
        both = instruction("У машины есть укрытие. В укрытие!", "calm")
        self.assertEqual(both.count("укры́тие"), 1)
        self.assertIn("маши́ны", both)
        for line in ("Беги!", "В укрытиях.", "Супермашины.", "У маши́ны.",
                     "Машины ключи лежат на столе.", "Свет в зеркалах.", "На зе́ркале."):
            self.assertEqual(instruction(line, "calm"), calm)

    def test_delivery_matches_the_line(self):
        examples = {
            "sharp": ("По нам стреляют!", "Беги!", "Лусия: Беги к машине!"),
            "urgent_warning": ("Сзади! Прикрой меня!", "Под огнём! Уходи!", "Беги! Они уже близко."),
            "quiet": ("Тихо. Он за дверью.", "Слышишь шаги?"),
            "tense": ("Нас заметили. Дверь открыта.", "Осторожно… Они уже здесь."),
            "warm": ("Всё, оторвались.", "Спасибо, что остался со мной.", "Я с тобой."),
            "question": ("Ты в порядке?", "«Куда дальше?»"),
            "calm": ("До встречи!", "По нам не стреляют.", "Беги за хлебом!",
                     "Он спросил, кто сзади.", "Кажется, мы ещё не оторвались.", "Я с тобой не согласен."),
        }
        for expected, lines in examples.items():
            for line in lines:
                with self.subTest(line=line):
                    self.assertEqual(worker["qwen_design_delivery"](line), expected)

    def test_immediate_danger_takes_priority_over_a_question(self):
        self.assertEqual(worker["qwen_design_delivery"]("Ты в порядке? Прикрой меня!"), "urgent_warning")

    def test_orders_and_personal_pleas_have_different_deliveries(self):
        classify = worker["qwen_design_delivery"]
        for line in ("В укрытие!", "Руки вверх!", "Джейсон: Стоять!", "Не двигаться!",
                     "Стой на месте!", "Не сопротивляйтесь!"):
            self.assertEqual(classify(line), "sharp", line)
        for line in ("Подожди! Ты не понимаешь!", "Лусия: «Нет, подождите! Вы же не понимаете!»",
                     "Отпусти меня! Мне надо вернуться!", "Пустите! Мне нужно вернуться к сыну!",
                     "Пожалуйста, не уходи!", "Прошу тебя, не оставляй меня здесь.",
                     "Постой ты не понимаешь", "Не бросай меня, мне страшно!",
                     "Мне страшно. Не уходи!", "Подожди! Ты не понимаешь?!", "Не уходи! Не уходи!",
                     "Нет, подожди! Нет, я сказала, подожди!",
                     "Мне надо вернуться в кафе. Вы не понимаете! Мне надо вернуться в кафе!"):
            self.assertEqual(classify(line), "pleading", line)

    def test_fear_requires_more_than_a_polite_request_or_punctuation(self):
        classify = worker["qwen_design_delivery"]
        for line in ("Подожди, пожалуйста!", "Пустите, пожалуйста.", "Подожди! Я закрою дверь.", "Отпусти кнопку!",
                     "Мне надо вернуться домой.", "Подожди, ты не понимаешь, как это работает.",
                     "Стоять тут ещё целый час.", "Подожди! — Ты не понимаешь!",
                     "Подожди! Джейсон: Ты не понимаешь!"):
            self.assertEqual(classify(line), "calm", line)
        self.assertEqual(classify("Ты не понимаешь?"), "question")
        self.assertEqual(classify("Руки вверх?"), "question")

    def test_a_plea_can_span_two_subtitles_from_the_same_speaker(self):
        delivery = worker["scene_delivery"]
        self.assertEqual(delivery("Лусия: Ты не понимаешь!", "ЛУСИЯ: Подожди!"), "pleading")
        self.assertEqual(delivery("Мне надо вернуться в кафе!", "Отпусти меня!"), "pleading")
        self.assertEqual(delivery("Стой!", "Умоляю!"), "pleading")
        self.assertEqual(delivery("Ты не понимаешь!", None), "calm")
        self.assertEqual(delivery("Джейсон: Ты не понимаешь!", "Лусия: Подожди!"), "calm")
        self.assertEqual(delivery("Ты не понимаешь!", "Лусия: Подожди!"), "calm")
        self.assertEqual(delivery("— Ты не понимаешь!", "— Подожди!"), "calm")
        self.assertEqual(delivery("— Лусия: Ты не понимаешь!", "— Лусия: Подожди!"), "pleading")
        self.assertEqual(delivery("Принеси ключи.", "Подожди! Ты не понимаешь!"), "calm")
        self.assertEqual(delivery("В укрытие!", "Подожди! Ты не понимаешь!"), "sharp")
        self.assertEqual(delivery("Мне вернут сына?", "Отпусти меня!"), "question")
        self.assertEqual(delivery("Не уходи!", "Не уходи!"), "pleading")
        self.assertEqual(delivery("Беги! Беги!", None), "urgent_warning")

    def test_change_of_intent_within_one_speakers_line(self):
        classify = worker["qwen_design_delivery"]
        for line in ("Стой! Это я.", "Лусия: Назад! Свои.", "Тише. Ты в безопасности."):
            self.assertEqual(classify(line), "reassure", line)
        for line in ("Слышишь шаги? Беги!", "Тихо. Ложись!", "Слышишь? В укрытие!"):
            self.assertEqual(classify(line), "raise_alarm", line)
        for line in ("Стой! Это я?", "Стой! Это я сказал.", "Стой! — Это я.",
                     "Слышишь? Джейсон: Беги!", "Ложись! Ложись!", "Спасибо! Это я.",
                     "Тихо. Ложись спать.", "Слышишь? Беги за хлебом!", "Стой! Это я. Беги!"):
            self.assertNotIn(classify(line), ("reassure", "raise_alarm"), line)
        delivery = worker["scene_delivery"]
        self.assertEqual(delivery("К машине.", "Стой! Это я."), "calm")
        self.assertEqual(delivery("К машине.", "Слышишь? В укрытие!"), "focused")

    def test_only_the_next_direction_inherits_tension(self):
        delivery = worker["scene_delivery"]
        self.assertEqual(delivery("К машине.", "Мы закончили."), "calm")
        self.assertEqual(delivery("К машине.", "Нас заметили!"), "focused")
        self.assertEqual(delivery("За мной.", "К машине."), "calm")
        self.assertEqual(delivery("Сюда.", None), "calm")
        self.assertEqual(delivery("Всё, оторвались.", "Беги!"), "warm")
        self.assertEqual(delivery("Сюда.", "Беги! Всё, оторвались."), "calm")
        self.assertEqual(delivery("К машине?", "Беги!"), "question")
        self.assertEqual(delivery("До встречи!", "Беги!"), "calm")

    def test_speaker_labels_delimit_context(self):
        delivery = worker["scene_delivery"]
        self.assertEqual(delivery("Лусия: К машине.", "ЛУСИЯ: Беги!"), "focused")
        self.assertEqual(delivery("Джейсон: К машине.", "Лусия: Беги!"), "calm")
        self.assertEqual(delivery("К машине.", "Лусия: Беги!"), "calm")


class VoiceDesignLeadInTests(unittest.TestCase):
    def test_long_lead_in_across_two_packets_preserves_breath_and_internal_pause(self):
        trim = worker["trim_design_lead_in"]
        quiet = array("h", [2] * 7680).tobytes()
        breath = array("h", [-10] * 300 + [160] * 2400).tobytes()
        phrase = breath + quiet + breath
        packets = [(quiet, 24000), (quiet[:4800] + phrase, 24000), (quiet, 24000)]
        result = list(trim(packets))
        self.assertEqual(result, [(quiet[:2400] + phrase, 24000), packets[-1]])

    def test_short_onset_streams_immediately_and_all_silence_passes_through(self):
        trim = worker["trim_design_lead_in"]
        first = (b"\x00\x00" * 1500 + b"\x09\x00", 24000)
        def active():
            yield first
            self.fail("An audible packet must be sent without waiting for another")
        self.assertEqual(next(trim(active())), first)
        silent = (b"\x00\x00" * 7680, 24000)
        self.assertEqual(list(trim([silent])), [silent])
        self.assertEqual(list(trim([])), [])
        self.assertEqual(b"".join(p for p, _ in trim([silent] * 3)), silent[0] * 3)


class ActionPauseTests(unittest.TestCase):
    def test_only_middle_of_long_quiet_run_is_cut_regardless_of_packet_boundaries(self):
        trim = worker["shorten_pauses"]
        voiced = array("h", [-12000] * 240).tobytes()
        frames = [array("h", [i] * 240).tobytes() for i in range(1, 41)]
        onset = array("h", [180] * 240).tobytes()
        ending = array("h", [750] * 71).tobytes()
        pcm = voiced + b"".join(frames) + onset + b"".join(frames[:7]) + ending
        expected = voiced + b"".join(frames[:4] + frames[-4:]) + onset + b"".join(frames[:7]) + ending
        for size in (110, 1422, 15360, len(pcm)):
            packets = ((pcm[i:i + size], 24000) for i in range(0, len(pcm), size))
            self.assertEqual(b"".join(data for data, _ in trim(packets)), expected)

    def test_first_voice_packet_is_sent_immediately_and_soft_speech_is_preserved(self):
        trim = worker["shorten_pauses"]
        pcm = array("h", [900] * 240 + [-20] * 2400).tobytes()
        def packets():
            yield pcm, 24000
            self.fail("First voiced packet must not wait for the next one")
        self.assertEqual(next(trim(packets())), (pcm, 24000))
        self.assertEqual(list(trim([])), [])

    def test_game_caps_lead_middle_and_tail_across_packet_boundaries(self):
        frame = lambda level: array("h", [level] * 240).tobytes()
        quiet, voice, consonant = frame(3), frame(-24000), frame(320)
        pcm = quiet * 60 + voice + quiet * 80 + consonant + quiet * 2 + voice + quiet * 70
        expected = quiet + voice + quiet * 3 + consonant + quiet * 2 + voice + quiet
        for size in (110, 1422, 15360, len(pcm)):
            packets = ((pcm[i:i+size], 24000) for i in range(0, len(pcm), size))
            actual = b"".join(data for data, _ in worker["shorten_pauses"](packets, compact=True))
            self.assertEqual(actual, expected)

    def test_game_preserves_voiced_partial_frame_after_silence(self):
        voice = array("h", [8000] * 240).tobytes()
        quiet = bytes(480)
        ending = array("h", [400] * 67).tobytes()
        packets = [(voice + quiet * 20 + ending, 24000)]
        actual = b"".join(data for data, _ in worker["shorten_pauses"](packets, compact=True))
        self.assertEqual(actual, voice + quiet * 3 + ending)


if __name__ == "__main__":
    unittest.main()
