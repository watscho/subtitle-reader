"""Bound MLX's unused buffers while keeping the synthesis worker and PCM identity unchanged."""
import json
import runpy
import sys


class WorkerInput:
    """Handle pressure notifications when the worker asks for its next utterance."""

    def __init__(self, stream, clear_cache):
        self.stream = stream
        self.clear_cache = clear_cache

    def __getattr__(self, name):
        return getattr(self.stream, name)

    def __iter__(self):
        for line in self.stream:
            if json.loads(line) == {"control": "trimFreeMemory"}:
                try:
                    self.clear_cache()
                except RuntimeError as error:
                    print(f"MLX could not clear unused buffers: {error}", file=sys.stderr)
            else:
                yield line


def launch(worker, runtime, backend):
    if backend not in ("voxcpm2", "fish-s2-pro"):
        raise ValueError(f"Unexpected backend for MLX cache policy: {backend}")
    import mlx.core as mx
    mx.set_cache_limit(512 * 1024**2)
    original_input, original_arguments = sys.stdin, sys.argv
    try:
        sys.stdin = WorkerInput(original_input, mx.clear_cache)
        sys.argv = [str(worker), str(runtime), backend]
        runpy.run_path(str(worker), run_name="__main__")
    finally:
        sys.stdin, sys.argv = original_input, original_arguments


if __name__ == "__main__":
    launch(*sys.argv[1:])
