import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path

from score import matching_label
from score_audio import summarize


class MatchingLabelTests(unittest.TestCase):
    def test_overlapping_identical_captions_follow_the_speaker(self):
        labels = [{'name': name, 'text': 'Беги!'} for name in ('Джейсон', 'Лусия')]
        for expected in [0, 1, 1]:
            self.assertEqual(matching_label(labels, range(2), 'Беги!', labels[expected]['name']), expected)

    def test_bad_name_does_not_hide_an_otherwise_matching_line(self):
        labels = [{'name': 'Джейсон', 'text': 'Сюда!'}, {'name': 'Лусия', 'text': 'В машину!'}]
        self.assertEqual(matching_label(labels, range(2), 'Сюда!', 'Лусия'), 0)
        self.assertIsNone(matching_label(labels, [], 'Сюда!', 'Джейсон'))

    def test_audio_replays_of_same_ocr_input_have_separate_timings(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            annotations = root / 'labels.tsv'
            annotations.write_text('scene\tfirst\tend\tname\ttext\nx\t0\t5\tJason\tGo!\n')
            runs = [root / 'first', root / 'second']
            for run, pcm in zip(runs, [.2, .4]):
                run.write_text(json.dumps(dict(source='x.jsonl', frame=.2, pcm=pcm,
                                               scheduled=pcm, name='Jason', text='Go!')))
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                summarize('x', runs, annotations)
            rows = output.getvalue().splitlines()
            self.assertEqual(len(rows), 2)
            self.assertIn('[200.0, 200.0]', rows[0])
            self.assertIn('[400.0, 400.0]', rows[1])
