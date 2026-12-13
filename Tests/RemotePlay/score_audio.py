"""Summarize scheduled audio buffers against the visible subtitle timeline."""
import argparse
import csv
import json
from pathlib import Path

from score import matching_label, percentiles


def summarize(scene, recordings, annotations):
    with annotations.open() as source:
        labels = [r for r in csv.DictReader(source, delimiter='\t') if r['scene'] == scene]
    grouped = {}
    for recording in recordings:
        for line in recording.read_text().splitlines():
            if not line.startswith('{'):
                continue
            row = json.loads(line)
            fps = row.get('fps', 5)
            start = row['frame'] * fps
            active = [i for i, label in enumerate(labels)
                      if int(label['first']) <= round(start) < int(label['end'])]
            i = matching_label(labels, active, row['text'], row.get('name', ''))
            group = grouped.setdefault((recording, row['source']), {})
            if i is not None and i not in group:
                visible = int(labels[i]['first']) / fps
                group[i] = [(row[key] - visible) * 1000 for key in ('pcm', 'scheduled')]
    for (recording, source), group in grouped.items():
        print(recording, source, 'matched', len(group), '/', len(labels),
              'first PCM p50/p95 ms', percentiles([x[0] for x in group.values()]),
              'scheduled p50/p95 ms', percentiles([x[1] for x in group.values()]))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('scene')
    parser.add_argument('recordings', type=Path, nargs='+')
    parser.add_argument('--annotations', type=Path, default=Path(__file__).with_name('annotations.tsv'))
    options = parser.parse_args()
    summarize(options.scene, options.recordings, options.annotations)
