import unittest
from pathlib import Path
from runpy import run_path


WORKER = Path(__file__).resolve().parents[1] / "Voice" / "experimental_worker.py"
qwen_delivery = run_path(str(WORKER))["qwen_delivery"]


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


if __name__ == "__main__":
    unittest.main()
