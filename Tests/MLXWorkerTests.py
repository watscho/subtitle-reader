"""Check the launch policy without loading MLX, network resources or model weights."""
import contextlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


class MLXWorkerTests(unittest.TestCase):
    def test_trim_runs_between_requests_with_weights_still_loaded(self):
        from_run = module('bootstrap', ROOT / 'Voice/mlx_worker_bootstrap.py')
        mx = types.ModuleType('mlx.core')
        def log(message):
            print(message)
        mx.set_cache_limit = lambda size: log(f'limit {size}')
        mx.clear_cache = lambda: log('clear')
        mlx = types.ModuleType('mlx')
        mlx.core = mx
        with tempfile.TemporaryDirectory() as tmp:
            worker = Path(tmp, 'experimental_worker.py')
            worker.write_text("""import json, sys
print('load', sys.argv[1:])
for line in sys.stdin:
    message = json.loads(line)
    print('synthesize', message['text'])
    print('finished')
""")
            requests = '{"text":"first"}\n{ "control": "trimFreeMemory" }\n{"text":"second"}\n'
            for backend in ('voxcpm2', 'fish-s2-pro'):
                with patch.dict(sys.modules, {'mlx': mlx, 'mlx.core': mx}), \
                     patch.object(sys, 'stdin', io.StringIO(requests)), \
                     contextlib.redirect_stdout(io.StringIO()) as stdout:
                    from_run.launch(worker, tmp, backend)
                self.assertEqual(stdout.getvalue().splitlines(), [
                    'limit 536870912', f"load ['{tmp}', '{backend}']", 'synthesize first', 'finished',
                    'clear', 'synthesize second', 'finished'])

    def test_benchmark_uses_selected_bundle_and_its_launch_policy(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp, 'Previous.app')
            resources = app / 'Contents/Resources'
            resources.mkdir(parents=True)
            with patch.dict(os.environ, {'SUBTITLE_READER_BENCHMARK_APP': str(app)}):
                measure = module('measure', ROOT / 'Tools/voice-benchmark/measure.py')
            bootstrap = resources / 'mlx_worker_bootstrap.py'
            self.assertEqual(measure.command('voxcpm2')[3], str(resources / 'experimental_worker.py'))
            bootstrap.touch()
            for backend in ('voxcpm2', 'fish-s2-pro'):
                self.assertEqual(measure.command(backend)[3:5], [str(bootstrap), str(resources / 'experimental_worker.py')])
            for backend in ('qwen', 'qwen-design', 'kokoro', 'silero', 'piper', 'macos'):
                self.assertNotIn(str(bootstrap), measure.command(backend))
            for backend in ('xtts-v2', 'f5-tts-ru', 'espeech'):
                self.assertEqual(measure.command(backend)[3], str(resources / 'cloning_worker.py'))
