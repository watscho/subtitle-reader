"""Match a successful VoiceScenePlayback run's completion order to its macOS SpeechTiming events."""
import argparse
import csv
import json
import math
import re
import statistics
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("log", type=Path, help="ndjson from macOS log show --info --style ndjson")
parser.add_argument("run", type=Path, help="stdout of the integration test")
parser.add_argument("output", type=Path, help="destination for per-line JSON and statistics")
args = parser.parse_args()
run = args.run.read_text()
lang, pid = re.search(r"^(ru|en) voice scene process (\d+)$", run, re.M).groups()
if not re.search(rf"^{lang}: validated 23 PCM files,.*All 23 cached lines also played individually", run, re.M):
    raise ValueError("The complete test run must pass before timings can be paired to completed lines")
with Path(__file__).with_name("scenes.tsv").open() as file:
    cues = list(csv.DictReader(file, delimiter="\t"))
phases = []
for stage, scene, numbers in re.findall(
    rf"^{lang} (normal live|critical cache) (\w+): completed \d+/\d+, fixture rows \[([\d, ]+)\]", run, re.M
):
    selected = [c for c in cues if c["scene"] == scene]
    for n in map(int, numbers.split(",")):
        phases.append((stage, n, selected[n - 1]))
if len(re.findall(rf"^{lang} (normal live|critical cache) ", run, re.M)) != 6:
    raise ValueError("Three live scenes and three cached scenes are required")
for scene in dict.fromkeys(c["scene"] for c in cues):
    phases.extend(("critical individual", i, c) for i, c in enumerate((c for c in cues if c["scene"] == scene), 1))
events = []
expired = 0
for line in args.log.read_text().splitlines():
    entry = json.loads(line)
    if (entry.get("processID") == int(pid) and entry.get("category") == "SpeechTiming"
            and entry.get("subsystem") == "local.subtitlesreader.reader"):
        fields = dict(pair.split("=", 1) for pair in entry["eventMessage"].split() if "=" in pair)
        if fields.get("event") == "expired_game_dialogue":
            expired += int(fields["count"])
        elif "voice" in fields and "first_pcm_ms" in fields:
            events.append(entry)
events.sort(key=lambda event: event["machTimestamp"])
if len(events) != len(phases):
    raise ValueError(f"Expected {len(phases)} first-buffer events, found {len(events)}")
rows = []
for (phase, index, cue), event in zip(phases, events):
    fields = dict(pair.split("=", 1) for pair in event["eventMessage"].split() if "=" in pair)
    voice = fields.pop("voice")
    expected = ("aidar" if cue["role"] == "jason" else "kseniya") if lang == "ru" else (
        "en_1" if cue["role"] == "jason" else "en_0")
    if voice != expected:
        raise ValueError(f"Unexpected voice {voice} for {phase} {cue['scene']} {index}")
    stages = {k: int(fields[k]) for k in ("capture_ms", "queue_ms", "first_pcm_ms", "schedule_ms")}
    rows.append(dict(phase=phase, scene=cue["scene"], row=index, role=cue["role"], text=cue[lang],
                     voice=voice, route=fields.get("route"), occurrence_id=fields.get("occurrence"),
                     **stages, arrival_to_first_scheduled_ms=sum(stages.values())))
summary = []
for phase in dict.fromkeys(r["phase"] for r in rows):
    for scene in ["all", "station", "junction", "market"]:
        times = sorted(r["arrival_to_first_scheduled_ms"] for r in rows if r["phase"] == phase
                       and (scene == "all" or r["scene"] == scene))
        if not times:
            continue
        summary.append(dict(phase=phase, scene=scene, n=len(times), median_ms=statistics.median(times),
                            p95_ms=times[math.ceil(0.95 * len(times)) - 1], max_ms=times[-1]))
args.output.write_text(json.dumps(dict(language=lang, rows=rows, summary=summary, expired=expired), ensure_ascii=False, indent=2) + "\n")
for s in summary:
    if s["scene"] == "all":
        print(lang, s)
