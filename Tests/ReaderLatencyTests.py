"""Exercise timing attribution against the same scene rows as VoiceScenePlayback."""
import csv
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


TOOLS = Path(__file__).resolve().parents[1] / "Tools" / "voice-benchmark"


class ReaderLatencyTests(unittest.TestCase):
    def test_expirations_do_not_shift_the_next_scheduled_buffer(self):
        with (TOOLS / "scenes.tsv").open() as source:
            cues = list(csv.DictReader(source, delimiter="\t"))
        run = ["en voice scene process 42"]
        events = []

        def event(message):
            events.append(dict(processID=42, subsystem="local.subtitlesreader.reader",
                               category="SpeechTiming", machTimestamp=len(events), eventMessage=message))

        def start(cue, route):
            voice = "en_1" if cue["role"] == "jason" else "en_0"
            event(f"voice={voice} capture_ms=1 queue_ms=2 first_pcm_ms=3 schedule_ms=4 "
                  f"route={route} occurrence=id-{len(events)}")

        for stage, route in [("normal live", "synthesis"), ("critical cache", "cache")]:
            for scene in ("station", "junction", "market"):
                rows = [cue for cue in cues if cue["scene"] == scene]
                kept = list(range(1, len(rows) + 1))
                if scene == "junction":
                    event("event=expired_game_dialogue count=2")
                    kept = kept[2:]
                run.append(f"en {stage} {scene}: completed {len(kept)}/{len(rows)}, fixture rows {kept}")
                for i in kept:
                    start(rows[i - 1], route)
        for cue in cues:
            start(cue, "cache")
        run.append("en: validated 23 PCM files, filled 2 missing files. All 23 cached lines also played individually")
        with tempfile.TemporaryDirectory() as directory:
            log, transcript, output = (Path(directory) / name for name in ("log", "run", "results"))
            log.write_text("\n".join(map(json.dumps, reversed(events))))
            transcript.write_text("\n".join(run))
            subprocess.run([sys.executable, str(TOOLS / "reader_latency.py"), log, transcript, output],
                           check=True, stdout=subprocess.DEVNULL)
            result = json.loads(output.read_text())
        self.assertEqual(result["expired"], 4)
        self.assertEqual(len(result["rows"]), 65)
        self.assertEqual(result["rows"][5]["occurrence_id"], "id-6")
        self.assertEqual(result["rows"][5]["row"], 3)
        self.assertEqual(result["rows"][-1]["route"], "cache")
        self.assertEqual(result["rows"][-1]["arrival_to_first_scheduled_ms"], 10)
