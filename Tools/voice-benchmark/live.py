"""Wall-clock game queue benchmark. Run after measure.py with the same output directory."""
import base64
import ctypes
import json
import queue
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from pathlib import Path
from measure import HERE, VOICES, command


def run(backend, root, bridge, memory):
    previous = json.loads((root / (backend+'.json')).read_text())
    scenes = {scene: [x for x in previous['lines'] if x['scene']==scene] for scene in ('station','junction','market')}
    assert list(map(len, scenes.values())) == [5,8,10]
    base = {'qwen':1.25, 'qwen-design':1.25, 'voxcpm2':1.15, 'fish-s2-pro':1}.get(backend, 1.12)
    def mem(pid):
        current, peak = ctypes.c_uint64(), ctypes.c_uint64()
        if memory(pid, ctypes.byref(current), ctypes.byref(peak)):
            return None
        return [current.value, peak.value]
    def services():
        ps = subprocess.check_output(['ps','-U',str(__import__('os').getuid()),'-o','pid=,comm='], text=True)
        return {int(line.split()[0]): Path(line.strip().split(None,1)[1]).name for line in ps.splitlines()
                if any(s in line for s in ('Synthesizer.appex/', 'SpeechSynthesisServerXPC.xpc/','TextToSpeechMaui', 'synthesisprovider'))}
    tracked = services() if backend == 'macos' else {}
    baseline = {str(k):[v, mem(k)] for k,v in tracked.items()}
    with (root / (backend+'.live.stderr')).open('w') as log, subprocess.Popen(
            [str(bridge)], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as q, subprocess.Popen(
            command(backend), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log) as p:
        try:
            messages = queue.Queue()
            def read():
                try:
                    for line in p.stdout:
                        messages.put(json.loads(line))
                finally:
                    messages.put(None)
            threading.Thread(target=read, daemon=True).start()
            assert messages.get(timeout=300)['ready']
            ready = mem(p.pid)
            assert ready
            result = dict(backend=backend, command=p.args, ready=ready, scenes=[], services_before=baseline, services_peak={})
            for name,cues in scenes.items():
                clock = time.monotonic()
                prev = last_sample = last_services = -1
                pos, waiting, peak_waiting = 0, 0, 0
                current = None
                spoken = []
                sampled = 0
                start_peak = mem(p.pid)[1]
                speed = base
                while True:
                    now = time.monotonic()-clock
                    if now > 180: raise TimeoutError(name)
                    if current:
                        current['heard'] = min(current['supplied'], current['heard'] + max(0,now-prev)*speed)
                        while not messages.empty():
                            msg = messages.get_nowait()
                            if not msg or msg.get('failed') or msg['id'].lower()!=current['id']: raise RuntimeError(msg)
                            if msg.get('pcm'):
                                if not current['supplied']: spoken[-1]['first'] = now
                                current['supplied'] += len(base64.b64decode(msg['pcm']))/(2*msg.get('sampleRate',24000))
                            elif msg.get('finished') is False: raise RuntimeError('worker failed without audio')
                            if msg.get('finished') is not False: current['done'] = True
                        if current['done'] and current['heard'] >= current['supplied']:
                            assert current['supplied'] > 0
                            spoken[-1]['audio'] = current['supplied']
                            current = None
                    arrivals = []
                    while pos < len(cues) and cues[pos]['at'] <= now:
                        arrivals.append({k:cues[pos][k] for k in ('at','text','role')})
                        pos+=1
                    remaining = (max(current['supplied'], current['estimate'] if not current['done'] else 0)
                                 - current['heard'] if current else 0)
                    event = dict(now=now, base=base, remaining=remaining, idle=current is None,
                                 visible=now < cues[-1]['at']+2, adaptive=backend in ('macos','kokoro','silero'),
                                 reset=prev<0,cues=arrivals)
                    q.stdin.write((json.dumps(event)+'\n').encode()); q.stdin.flush()
                    response = json.loads(q.stdout.readline())
                    waiting = response['waiting']
                    peak_waiting = max(waiting,peak_waiting)
                    speed = response['speed']
                    if response.get('text'):
                        text = response['text']
                        index = next(i for i,x in enumerate(previous['lines']) if x['text']==text)
                        cue = previous['lines'][index]
                        speaker = VOICES[backend][int(cue['role']=='lucia' or (cue['role']=='background' and index%2))]
                        rid = str(uuid.uuid4())
                        request = dict(id=rid, speaker=speaker, text=text, compactPauses=True)
                        p.stdin.write((json.dumps(request)+'\n').encode()); p.stdin.flush()
                        estimate = max(.35, sum((1/14 if c.isalpha() else .22 if c.isdigit() else .12 if c in ',;:—'
                                                 else .20 if c in '.!?…' else 0) for c in text))
                        current = dict(id=rid, estimate=estimate, heard=0., supplied=0., done=False)
                        spoken.append(dict(text=text, role=cue['role'], at=cue['at'], dispatched=now))
                    if now-last_sample >= .05:
                        sampled = max(sampled, mem(p.pid)[0]); last_sample=now
                        if backend=='macos':
                            if now-last_services >= 1:
                                tracked.update(services()); last_services=now
                            for pid, label in tracked.items():
                                usage=mem(pid)
                                if usage:
                                    key=str(pid)
                                    old=result['services_peak'].get(key, [label,0])
                                    result['services_peak'][key]=[label,max(usage[0],old[1])]
                    if pos==len(cues) and not waiting and current is None: break
                    prev=now
                    time.sleep(.012)
                end, lifetime = mem(p.pid)
                peak = max(sampled, end, lifetime if lifetime > start_peak else 0)
                result['scenes'].append(dict(scene=name, offered=len(cues), spoken=spoken, peak_bytes=peak,
                                             end_bytes=end,lifetime_bytes=lifetime,max_waiting=peak_waiting,end_s=now))
                (root / (backend+'.live.json')).write_text(json.dumps(result,ensure_ascii=False)+'\n')
                print(backend, name, len(spoken), '/', len(cues), 'peak GiB', round(peak/2**30,2), flush=True)
        finally:
            p.terminate(); q.terminate()


if __name__=='__main__':
    root=Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as temp:
        lib=Path(temp)/'memory.dylib'
        bridge=Path(temp)/'queue'
        subprocess.run(['clang','-dynamiclib',str(HERE/'footprint.c'),'-o',str(lib)],check=True)
        src=HERE.parents[1]/'Sources'
        subprocess.run(['swiftc', '-module-cache-path',temp+'/cache',*[str(src/x) for x in (
            'AppLanguage.swift','SubtitleLine.swift','SubtitleQueue.swift')],str(HERE/'LiveQueue.swift'),'-o',str(bridge)],check=True)
        memory=ctypes.CDLL(str(lib)).worker_memory
        for backend in sys.argv[2:] or list(VOICES):
            print('Starting live queue',backend,flush=True)
            run(backend,root,bridge,memory)
