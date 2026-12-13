"""Compare stored dialogue against on-screen intervals, including harm to already correct OCR."""
import argparse
import csv
import json
from pathlib import Path

from score import distance, matching_label, norm


def compare(annotation_file, scene, observations, history):
    with annotation_file.open() as stream:
        labels = [r for r in csv.DictReader(stream, delimiter="\t")
                  if r["scene"] == scene and r["kind"] == "dialogue"]
    baseline = [json.loads(line) for line in observations.read_text().splitlines()]
    saved = [json.loads(line) for line in history.read_text().splitlines()]
    if [f["t"] for f in baseline] != [f["t"] for f in saved]:
        raise ValueError("The observations and history must share the same frame times")
    metrics = {}
    for key, frames in [("baseline", baseline), ("library", saved)]:
        seen = set()
        duplicates = extras = wrong_speaker = harmful = helpful = unchanged_error = 0
        for frame in frames:
            index = round(frame["t"] * frame.get("fps", 5))
            visible = [i for i, row in enumerate(labels) if int(row["first"]) <= index < int(row["end"])]
            for event in frame["events"]:
                if key == "baseline" and frame["objective"] and event["text"] == frame["objective"]:
                    continue
                raw = event.get("raw", event["text"])
                i = matching_label(labels, visible, raw, event["name"])
                if i is None:
                    extras += 1
                    continue
                if i in seen:
                    duplicates += 1
                    continue
                seen.add(i)
                wrong_speaker += norm(event["name"]) != norm(labels[i]["name"])
                expected = norm(labels[i]["text"])
                original = distance(norm(raw), expected)
                corrected = distance(norm(event["text"]), expected)
                helpful += corrected < original
                harmful += corrected > original
                unchanged_error += corrected == original and corrected > 0
        metrics[key] = dict(expected=len(labels), hits=len(seen), misses=len(labels) - len(seen),
                            duplicates=duplicates, extras=extras, wrong_speaker=wrong_speaker,
                            helpful=helpful, harmful=harmful, unchanged_error=unchanged_error)
    return metrics


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scene")
    for arg in ["annotations", "observations", "history"]:
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    print(json.dumps(compare(args.annotations, args.scene, args.observations, args.history), indent=2))
