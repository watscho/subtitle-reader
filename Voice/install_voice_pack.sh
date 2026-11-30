#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077

backend="${1:-}"
root="${2:-}"
operation="${3:-install}"
if [[ -z "$root" || ( "$backend" != silero && "$backend" != kokoro && "$backend" != qwen \
      && "$backend" != qwen-design && "$backend" != piper ) \
      || ( "$operation" != install && "$operation" != --remove ) \
      || ( "$operation" == --remove && "$backend" == piper ) ]]; then
    echo "Usage: $0 silero|kokoro|qwen|qwen-design|piper /path/to/voice-models [--remove (except Piper)]" >&2
    exit 64
fi
resources="$(cd "$(dirname "$0")" && pwd -P)"
mkdir -p "$root"
if [[ "${4:-}" != --locked ]]; then
    exec /usr/bin/lockf -k -t 0 "$root/.$backend.lock" /bin/bash "$resources/install_voice_pack.sh" "$backend" "$root" "$operation" --locked
fi

destination="$root/$backend"
if [[ "$operation" == --remove ]]; then
    rm -rf -- "$destination"
    exit 0
fi

exec 3>&1
exec > "$root/.$backend.install.log" 2>&1
trap '' PIPE
phase() { printf '%s\n' "$1" >&3 || true; }

if [[ "$backend" == silero ]]; then
    required=(v5_6_ru.pt v3_en.pt)
elif [[ "$backend" == kokoro ]]; then
    required=(kokoro-v1.0.int8.onnx voices-v1.0.bin)
elif [[ "$backend" == piper ]]; then
    required=(runtime-ready)
else
    required=(model/config.json model/model.safetensors model/speech_tokenizer/model.safetensors)
    if [[ "$backend" == qwen ]]; then required+=(reference.wav reference.txt); fi
fi
complete() {
    local folder="$1" file
    [[ -x "$folder/venv/bin/python" ]] || return 1
    for file in "${required[@]}"; do
        [[ -s "$folder/$file" ]] || return 1
    done
}

if complete "$destination"; then exit 0; fi
staging="$root/.$backend.download"
mkdir -p "$staging"
bootstrap="$(mktemp -d "$root/.$backend.setup.XXXXXX")"
trap 'rm -rf "$bootstrap"' EXIT

download_verified() {
    local url="$1" path="$2" expected="$3"
    if [[ -f "$path" ]] && checksum_matches "$path" "$expected"; then return; fi
    /usr/bin/curl -q --fail --location --silent --show-error --retry 2 --connect-timeout 20 \
        --speed-limit 1024 --speed-time 45 --max-time 900 \
        --output "$path.part" "$url"
    checksum_matches "$path.part" "$expected" || { echo "Checksum mismatch for $url"; return 1; }
    mv -f "$path.part" "$path"
}

checksum_matches() {
    [[ "$(/usr/bin/shasum -a 256 "$1" | /usr/bin/cut -d ' ' -f 1)" == "$2" ]]
}

phase preparing
archive="$bootstrap/uv.tar.gz"
download_verified 'https://github.com/astral-sh/uv/releases/download/0.13.5/uv-aarch64-apple-darwin.tar.gz' \
    "$archive" 743f85035a1996ecb350659e01cd9faea9709829be09b1b4b03c73eaf3c9cd73
/usr/bin/tar -xzf "$archive" -C "$bootstrap" --strip-components=1 uv-aarch64-apple-darwin/uv
uv="$bootstrap/uv"
export UV_PYTHON_INSTALL_DIR="$root/.python"
export UV_CACHE_DIR="$bootstrap/cache"
python="$staging/venv/bin/python"
if [[ ! -x "$python" ]]; then
    "$uv" --no-config venv --managed-python --python 3.12 --relocatable "$staging/venv"
fi

phase dependencies
if [[ "$backend" == silero ]]; then
    "$uv" --no-config pip install --python "$python" --only-binary :all: 'torch==2.15.0'
    phase weights
    upstream='https://models.silero.ai/models/tts'
    download_verified "$upstream/ru/v5_6_ru.pt" "$staging/v5_6_ru.pt" \
        04cc9b1d08ce38bcaa9d02c488d80d3e6806d17f7eaa7c95982f36a3cbf50b2e
    download_verified "$upstream/en/v3_en.pt" "$staging/v3_en.pt" \
        02b71034d9f13bc4001195017bac9db1c6bb6115e03fea52983e8abcff13b665
elif [[ "$backend" == kokoro ]]; then
    "$uv" --no-config pip install --python "$python" --only-binary :all: 'kokoro-onnx==0.6.1'
    phase weights
    upstream='https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0'
    download_verified "$upstream/kokoro-v1.0.int8.onnx" "$staging/kokoro-v1.0.int8.onnx" \
        6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb
    download_verified "$upstream/voices-v1.0.bin" "$staging/voices-v1.0.bin" \
        bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d
elif [[ "$backend" == qwen || "$backend" == qwen-design ]]; then
    if [[ "$backend" == qwen-design ]]; then
        repository="mlx-community/Qwen3-TTS-12Hz-1.7B-VoiceDesign-4bit"
        revision="5c390979e4b93af5f2932f90742ca99c7dd04687"
    else
        repository="mlx-community/Qwen3-TTS-12Hz-0.6B-Base-8bit"
        revision="50f45ef0047cde7e84c2ef04326acb8ada2436a7"
    fi
    "$uv" --no-config pip install --python "$python" --only-binary :all: 'mlx-audio==0.6.8' 'mlx==0.32.4'
    phase weights
    HF_HOME="$bootstrap/huggingface" HF_HUB_DISABLE_IMPLICIT_TOKEN=1 HF_HUB_DISABLE_TELEMETRY=1 \
        HF_HUB_DISABLE_XET=1 HF_HUB_DOWNLOAD_TIMEOUT=45 \
        "$python" -I -B - "$staging" "$repository" "$revision" <<'PY'
from pathlib import Path
import sys
from huggingface_hub import snapshot_download

snapshot_download(sys.argv[2], revision=sys.argv[3], local_dir=Path(sys.argv[1]) / "model",
                  allow_patterns=["*.json", "*.txt", "*.safetensors"], max_workers=4)
PY
    if [[ "$backend" == qwen ]]; then
        cp "$resources/qwen-reference.wav" "$staging/reference.wav"
        cp "$resources/qwen-reference.txt" "$staging/reference.txt"
    fi
else
    "$uv" --no-config pip install --python "$python" --only-binary :all: 'piper-tts==1.4.2'
    "$python" -I -B -c 'from piper import PiperVoice'
    printf 'piper-tts 1.4.2\n' > "$staging/runtime-ready"
fi

phase verifying
complete "$staging"
if [[ "$backend" == silero ]]; then
    "$python" -I -B "$resources/silero_worker.py" "$staging" --verify </dev/null >/dev/null
elif [[ "$backend" != piper ]]; then
    "$python" -I -B "$resources/experimental_worker.py" "$staging" "$backend" </dev/null >/dev/null
fi

# Publish only a working pack. Preserve an older incomplete install if the rename fails.
"$python" -I -B - "$staging" "$destination" <<'PY'
from pathlib import Path
import os
import sys
from uuid import uuid4

staged, destination = map(Path, sys.argv[1:])
previous = None
if os.path.lexists(destination):
    previous = destination.with_name(f".{destination.name}.previous-{uuid4().hex}")
    destination.rename(previous)
try:
    staged.rename(destination)
except OSError:
    if previous is not None:
        previous.rename(destination)
    raise
PY
