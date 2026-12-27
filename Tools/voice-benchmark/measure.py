"""Measure the shipped macOS synthesis workers, one at a time. Run with an output directory argument."""
import argparse
import base64
import csv
import ctypes
import hashlib
import json
import os
import queue
import subprocess
import tempfile
import threading
import time
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
APP = Path(os.environ.get('SUBTITLE_READER_BENCHMARK_APP', HERE.parents[1] / 'build/Subtitle Reader.app')) / 'Contents'
PACKS = Path.home() / 'Library/Application Support/Subtitle Reader/Voice Models'
VOICES = {
    'silero': ('aidar', 'kseniya'), 'kokoro': ('af_bella', 'af_heart'),
    'qwen-design': ('qwen_design_male_ru', 'qwen_design_ru'), 'qwen': ('qwen_ru', 'qwen_ru'),
    'voxcpm2': ('voxcpm2_male_ru', 'voxcpm2_female_ru'), 'fish-s2-pro': ('fish_male_ru', 'fish_female_ru'),
    'xtts-v2': ('xtts_male_ru', 'xtts_female_ru'), 'f5-tts-ru': ('f5_male_ru', 'f5_female_ru'),
    'espeech': ('espeech_male_ru', 'espeech_female_ru'),
    'macos': ('macos.ru:com.apple.voice.compact.ru-RU.Milena',) * 2,
}


def command(backend):
    pack = PACKS / backend
    if backend == 'macos':
        return [str(APP / 'MacOS/MacSpeechWorker')]
    resources = APP / 'Resources'
    cmd = [str(pack / 'venv/bin/python'), '-I', '-B']
    if backend == 'silero':
        return cmd + [str(resources / 'silero_worker.py'), str(pack)]
    bootstrap = resources / 'mlx_worker_bootstrap.py'
    if backend in ('voxcpm2', 'fish-s2-pro') and bootstrap.is_file():
        cmd.append(str(bootstrap))
    worker = 'cloning_worker.py' if backend in ('xtts-v2', 'f5-tts-ru', 'espeech') else 'experimental_worker.py'
    return cmd + [str(resources / worker), str(pack), backend]


def measure(backend, result, memory, cycles=1, stop_gib=None, idle=0):
    cmd = command(backend)
    rows = list(csv.DictReader((HERE / 'scenes.tsv').read_text().splitlines(), delimiter='\t')) * cycles
    with (result / (backend + '.stderr')).open('w') as log:
        start = time.monotonic()
        p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log,
                             env={**os.environ, 'HF_HUB_OFFLINE': '1', 'HF_HUB_DISABLE_TELEMETRY': '1'})
        try:
            messages = queue.Queue()
            def reader():
                try:
                    for line in p.stdout:
                        messages.put(json.loads(line))
                finally:
                    messages.put(None)
            threading.Thread(target=reader, daemon=True).start()
            def receive(timeout):
                msg = messages.get(timeout=max(.01, timeout))
                if msg is None or msg.get('failed'):
                    raise RuntimeError(f'worker stopped or failed, return code {p.poll()}')
                return msg
            def usage():
                cur, hi = ctypes.c_uint64(), ctypes.c_uint64()
                if memory(p.pid, ctypes.byref(cur), ctypes.byref(hi)) != 0:
                    raise RuntimeError('cannot measure footprint')
                return cur.value, hi.value
            if receive(300).get('ready') is not True:
                raise RuntimeError('worker did not start')
            ready, start_peak = usage()
            data = dict(backend=backend, command=cmd, ready_s=time.monotonic()-start, ready_bytes=ready,
                        startup_peak_bytes=start_peak, lines=[])
            samples = []
            threshold = stop_gib * 2**30 if stop_gib else None
            limit_hit = []
            stop = threading.Event()
            def sample():
                while not stop.wait(.05):
                    try:
                        current = usage()[0]
                    except RuntimeError:
                        return
                    samples.append(current)
                    if threshold and current >= threshold:
                        limit_hit.append(current)
                        p.terminate()
                        return
            threading.Thread(target=sample, daemon=True).start()
            try:
                for i, row in enumerate(rows):
                    language = 'en' if backend == 'kokoro' else 'ru'
                    text = row[language]
                    speaker = VOICES[backend][int(row['role'] == 'lucia' or
                                                   (row['role'] == 'background' and i % 2))]
                    request = dict(id=str(uuid.uuid4()), text=text, speaker=speaker, compactPauses=True)
                    t = time.monotonic()
                    samples.clear()
                    initial = usage()[0]
                    p.stdin.write((json.dumps(request) + '\n').encode())
                    p.stdin.flush()
                    chunks = []
                    pcm_hash = hashlib.sha256()
                    audio_format = []
                    while True:
                        timeout = t + 180 - time.monotonic()
                        if timeout <= 0:
                            raise TimeoutError('no terminal response')
                        response = receive(timeout)
                        if str(response['id']).lower() != request['id']:
                            raise RuntimeError('wrong response id')
                        if response.get('pcm'):
                            pcm = base64.b64decode(response['pcm'])
                            rate = response.get('sampleRate', 24000)
                            duration = len(pcm) / (2 * rate)
                            chunks.append([time.monotonic()-t, duration])
                            pcm_hash.update(pcm)
                            if not audio_format or audio_format[-1][0] != rate:
                                audio_format.append([rate, 0])
                            audio_format[-1][1] += len(pcm)
                        elif response.get('finished') is False:
                            raise RuntimeError('worker failed without audio')
                        if response.get('finished') is not False:
                            break
                    if not chunks:
                        raise RuntimeError('empty audio')
                    final, lifetime = usage()
                    data['lines'].append(dict(scene=row['scene'], at=float(row['at']), role=row['role'],
                        text=text, wall=time.monotonic()-t, chunks=chunks, bytes=max(initial, final, *samples),
                        end_bytes=final, lifetime_bytes=lifetime, pcm_sha256=pcm_hash.hexdigest(), pcm_format=audio_format))
                    if i+1 == len(rows) or rows[i+1]['scene'] != row['scene']:
                        print(backend, row['scene'], 'complete', flush=True)
                    (result / (backend+'.json')).write_text(json.dumps(data, ensure_ascii=False) + '\n')
                if idle:
                    time.sleep(idle)
                    data['idle_seconds'] = idle
                    data['idle_bytes'] = usage()[0]
                    (result / (backend+'.json')).write_text(json.dumps(data, ensure_ascii=False) + '\n')
            except RuntimeError:
                if not limit_hit:
                    raise
                data['stopped_on_line'] = len(data['lines']) + 1
                data['observed_at_stop_bytes'] = limit_hit[0]
                data['limit_gib'] = stop_gib
                print(backend, 'stopped at configured memory limit', flush=True)
                (result / (backend+'.json')).write_text(json.dumps(data, ensure_ascii=False) + '\n')
            finally:
                stop.set()
        finally:
            p.terminate()
            try:
                p.wait(10)
            except subprocess.TimeoutExpired:
                p.kill()
                p.wait()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('backends', nargs='*', default=list(VOICES))
    parser.add_argument('--cycles', type=int, default=1)
    parser.add_argument('--stop-gib', type=float)
    parser.add_argument('--idle-seconds', type=float, default=0)
    args = parser.parse_args()
    args.directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        lib = Path(tmp) / 'memory.dylib'
        subprocess.run(['clang', '-dynamiclib', str(HERE/'footprint.c'), '-o', str(lib)], check=True)
        memory = ctypes.CDLL(str(lib)).worker_memory
        failures = []
        for name in args.backends:
            print('Loading', name, flush=True)
            try:
                measure(name, args.directory, memory, args.cycles, args.stop_gib, args.idle_seconds)
            except Exception as exc:
                print('FAILED', name, repr(exc), flush=True)
                failures.append(name)
        raise SystemExit(bool(failures))
