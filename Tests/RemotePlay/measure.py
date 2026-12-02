"""Replay a pair of executables at capture cadence, sampling macOS whole-device GPU activity."""
import argparse
import json
import pathlib
import re
import statistics
import subprocess
import time


def measure(binary, mode, frames, base, sample_gpu=False):
    base.parent.mkdir(parents=True, exist_ok=True)
    with open(str(base) + '.jsonl', 'w') as stream, open(str(base) + '.time', 'w') as log:
        proc = subprocess.Popen(['/usr/bin/time', '-lp', str(binary), str(frames), mode, '--paced'],
                                stdout=stream, stderr=log)
        gpu = []
        gpu_trace = []
        while sample_gpu and proc.poll() is None:
            rows = pathlib.Path(str(base) + '.jsonl').read_text().splitlines()
            if rows:
                output = subprocess.check_output(['ioreg', '-r', '-c', 'AGXAccelerator', '-d', '1', '-w', '0'])
                match = re.search(rb'"Device Utilization %"=(\d+)', output)
                if match:
                    try:
                        t = json.loads(rows[-1])['t']
                    except json.JSONDecodeError:
                        continue
                    gpu.append(int(match[1]))
                    gpu_trace.append([t, gpu[-1]])
            time.sleep(.5)
        proc.wait()
        if proc.returncode:
            raise RuntimeError(f'{binary.name} failed, see {base}.time')
    times = pathlib.Path(str(base) + '.time').read_text()
    rows = [json.loads(line) for line in pathlib.Path(str(base) + '.jsonl').read_text().splitlines()]
    result = dict(frame_count=len(rows), source_count=sum(1 for f in (frames/'frames').iterdir() if f.is_file()),
                  gpu_mean=round(statistics.mean(gpu), 2) if gpu else None, gpu_samples=len(gpu),
                  cpu_percent=round(100 * rows[-1]['cpuSeconds'] / rows[-1]['wallSeconds'], 2) if rows else None,
                  peak_bytes=int(re.search(r'(\d+)\s+maximum resident set size', times)[1]))
    if gpu_trace:
        pathlib.Path(str(base) + '.gpu.json').write_text(json.dumps(gpu_trace) + '\n')
    pathlib.Path(str(base) + '.resources.json').write_text(json.dumps(result) + '\n')
    print(base.name, result, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('binaries', type=pathlib.Path)
    parser.add_argument('root', type=pathlib.Path, help='parent directory containing scene/frames directories')
    parser.add_argument('out', type=pathlib.Path)
    parser.add_argument('scenes', nargs='+')
    parser.add_argument('--gpu', action='store_true', help='sample device-wide GPU utilisation on a separate resource run')
    parser.add_argument('--modes', default='baseline,remote', help='comma-separated baseline,off,remote,v140-off,v140-remote')
    opts = parser.parse_args()
    builds = {'baseline': ('baseline', 'baseline'), 'remote': ('candidate', 'remote'),
              'off': ('candidate', 'off'), 'v140-off': ('v140', 'off'), 'v140-remote': ('v140', 'remote')}
    modes = opts.modes.split(',')
    if any(mode not in builds for mode in modes):
        parser.error('unknown mode in ' + opts.modes)
    for scene in opts.scenes:
        for mode in modes:
            binary, setting = builds[mode]
            measure(opts.binaries / binary, setting, opts.root / scene, opts.out / (scene + '.' + mode), opts.gpu)
