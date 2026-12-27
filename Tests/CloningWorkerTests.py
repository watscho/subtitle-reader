"""Check how the reference-clip voices prepare text and which files they install, without models."""
import importlib.util
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('cloning_worker', ROOT / 'Voice/cloning_worker.py')
worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker)


class CloningWorkerTests(unittest.TestCase):
    def test_passages_keep_every_word_within_the_limit(self):
        lines = [
            'Расслабься!',
            'Думаешь, мне обидно? Думаешь, я какая-то снежинка?',
            '— «Ну что?..» — спросил он. ' + 'Мы едем дальше, пока не стемнело, и никто нас не остановит. ' * 6,
            'слово ' * 90,
            'а' * 400,
        ]
        for line in lines:
            for limit in (120, 180):
                parts = worker.passages(' '.join(line.split()), limit)
                self.assertTrue(all(0 < len(part) <= limit for part in parts))
                self.assertEqual(re.findall(r'\w', ''.join(parts)), re.findall(r'\w', line))
        self.assertEqual(worker.passages(lines[1], 120), [lines[1]])
        self.assertEqual(worker.passages('Да. Нет. Стой!', 120), ['Да. Нет. Стой!'])
        self.assertEqual(worker.passages('...', 120), [])

    def test_only_a_closing_period_is_removed(self):
        self.assertEqual(worker.without_final_period('Под солнцем Леониды.'), 'Под солнцем Леониды')
        for text in ('Правда?', 'Стой!', 'Ну...', 'Раз. Два'):
            self.assertEqual(worker.without_final_period(text), text)

    def test_manifest_pins_every_required_file(self):
        rows = [line.split() for line in (ROOT / 'Voice/cloning.files').read_text().splitlines()]
        self.assertTrue(all(len(row) == 5 for row in rows))
        stress = {'teratts_ruaccent.py', 'ruaccent/nn/nn_omograph/turbo3.1/model.onnx',
                  'vocab.txt', 'vocos/config.yaml', 'vocos/pytorch_model.bin'}
        required = {'xtts-v2': {'config.json', 'vocab.json', 'model.pth', 'LICENSE.txt'},
                    'f5-tts-ru': stress | {'model.safetensors'}, 'espeech': stress | {'model.pt'}}
        self.assertEqual({row[0] for row in rows}, set(worker.VOICES))
        for backend, digest, size, source, path in rows:
            self.assertRegex(digest, r'^[0-9a-f]{64}$')
            self.assertGreater(int(size), 0)
            self.assertRegex(source, r'^[\w.-]+/[\w.-]+/resolve/[0-9a-f]{40}/\S+$')
            self.assertFalse(Path(path).is_absolute() or '..' in Path(path).parts)
        for backend, files in required.items():
            self.assertLessEqual(files, {row[4] for row in rows if row[0] == backend})


if __name__ == '__main__':
    unittest.main()
