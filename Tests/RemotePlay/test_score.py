import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path

from score import matching_label, score
from score_audio import summarize
from score_dialogue import compare


class MatchingLabelTests(unittest.TestCase):
    def test_gameplay_capture_rate_sets_frame_index_and_onset(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            labels = root / 'labels.tsv'
            labels.write_text('scene\tfirst\tend\tname\ttext\tkind\nx\t8\t10\tJason\tGo!\tdialogue\n')
            replay = root / 'events.jsonl'
            for metadata, fps in [({}, 5), ({'fps': 8}, 8)]:
                replay.write_text(json.dumps(dict(t=9 / fps, ms=35, match='Jason: Go!', objective='',
                                                  events=[dict(name='Jason', text='Go!')], **metadata)))
                result = score('x', replay, labels)
                self.assertEqual(result['hits'], 1)
                self.assertEqual(result['ocr'][0], 1000 / fps + 35)
                self.assertEqual(compare(labels, 'x', replay, replay)['library']['hits'], 1)
                audio = root / 'audio.jsonl'
                audio.write_text(json.dumps(dict(source='x', frame=9 / fps, name='Jason', text='Go!',
                                                 pcm=9 / fps, scheduled=9 / fps + .01, **metadata)))
                output = io.StringIO()
                with contextlib.redirect_stdout(output):
                    summarize('x', [audio], labels)
                delay = 1000 / fps + 10
                self.assertIn(f'scheduled p50/p95 ms [{delay}, {delay}]', output.getvalue())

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
