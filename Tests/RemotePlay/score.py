"""Score a recording replay against visible caption intervals and character labels."""
import argparse
import csv
import json
import math
import pathlib
import statistics
import unicodedata


def norm(text):
    return ' '.join(unicodedata.normalize('NFC', text.casefold()).replace('|', ' ').split())


def distance(a, b):
    previous = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        row = [i]
        for j, cb in enumerate(b, 1):
            row.append(min(previous[j] + 1, row[-1] + 1, previous[j-1] + (ca != cb)))
        previous = row
    return previous[-1]


def percentiles(items):
    if not items:
        return []
    return [round(statistics.median(items), 1), round(sorted(items)[math.ceil(len(items) * .95) - 1], 1)]


def matching_label(labels, active, text, speaker):
    spoken = norm(text)
    name = norm(speaker)
    candidates = []
    for index in active:
        expected = norm(labels[index]['text'])
        ratio = distance(spoken, expected) / max(1, len(spoken), len(expected))
        candidates.append((ratio, norm(labels[index]['name']) != name, index))
    ratio, _, index = min(candidates, default=(1, True, -1))
    return index if ratio <= .65 else None


def score(scene, replay, annotations):
    with annotations.open() as source:
        labels = [r for r in csv.DictReader(source, delimiter='\t') if r['scene'] == scene]
    data = [json.loads(line) for line in pathlib.Path(replay).read_text().splitlines()]
    detected = {}
    extras, repeats, bad_names = [], [], []
    char_errors = total_chars = raw_edits = raw_chars = 0
    blank_count = blank_events = 0
    for frame in data:
        fps = frame.get('fps', 5)
        i = round(frame['t'] * fps)
        active = [k for k, r in enumerate(labels) if int(r['first']) <= i < int(r['end'])]
        # Objectives appear beneath the dialogue, including when a second speaker is visible.
        expected = [labels[k] for k in sorted(active, key=lambda k: labels[k]['kind'] == 'objective')]
        raw_target = norm(' '.join((r['name'] + ': ' if r['name'] else '') + r['text'] for r in expected))
        raw_chars += len(raw_target)
        raw_edits += distance(raw_target, norm(frame['match']))
        if not active:
            blank_count += 1
            blank_events += len(frame['events'])
        for event in frame['events']:
            spoken = norm(event['text'])
            k = matching_label(labels, active, event['text'], event['name'])
            if k is None:
                extras.append(event['text'])
            elif k in detected:
                repeats.append(event['text'])
            else:
                label = labels[k]
                detected[k] = (frame.get('ready', frame['t'] + frame['ms'] / 1000) - int(label['first']) / fps) * 1000
                if norm(event['name']) != norm(label['name']):
                    bad_names.append(event['name'])
                char_errors += distance(spoken, norm(label['text']))
    for k, label in enumerate(labels):
        text = norm(label['text'])
        total_chars += len(text)
        if k not in detected:
            char_errors += len(text)
    short = [i for i, r in enumerate(labels) if r['kind'] == 'dialogue' and len(norm(r['text'])) <= 15]
    return dict(frames=len(data), events=len(labels), hits=len(detected), misses=len(labels)-len(detected),
                short=len(short), short_misses=sum(i not in detected for i in short), name_errors=len(bad_names),
                extras=extras, repeats=repeats, blank_frames=blank_count, blank_events=blank_events,
                char_errors=char_errors, chars=total_chars, raw_edits=raw_edits, raw_chars=raw_chars,
                ocr=percentiles(list(detected.values())), vision=percentiles([r['visionMS'] for r in data if 'visionMS' in r]),
                latency=list(detected.values()), frame_ms=percentiles([r['ms'] for r in data]),
                retries=sum(r.get('retry', False) for r in data))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('scene')
    parser.add_argument('replay', nargs='+')
    parser.add_argument('--annotations', type=pathlib.Path, default=pathlib.Path(__file__).with_name('annotations.tsv'))
    args = parser.parse_args()
    for path in args.replay:
        print(path, json.dumps(score(args.scene, path, args.annotations), ensure_ascii=False))
