#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077

backend="${1:-}"
root="${2:-}"
operation="${3:-install}"
if [[ -z "$root" || ( "$backend" != silero && "$backend" != terattsv2 && "$backend" != kokoro && "$backend" != qwen \
      && "$backend" != qwen-design && "$backend" != voxcpm2 && "$backend" != fish-s2-pro && "$backend" != piper \
      && "$backend" != xtts-v2 && "$backend" != f5-tts-ru && "$backend" != espeech ) \
      || ( "$operation" != install && "$operation" != --remove && ! ( "$backend" == silero && ( "$operation" == install-ru || "$operation" == install-en ) ) ) \
      || ( "$operation" == --remove && "$backend" == piper ) ]]; then
    echo "Usage: $0 silero|terattsv2|kokoro|qwen|qwen-design|voxcpm2|fish-s2-pro|xtts-v2|f5-tts-ru|espeech|piper /path/to/voice-models [--remove (except Piper)]" >&2
    exit 64
fi
resources="$(cd "$(dirname "$0")" && pwd -P)"
# These packs speak after a reference clip and run on PyTorch through cloning_worker.py.
cloning=false
case "$backend" in xtts-v2|f5-tts-ru|espeech) cloning=true ;; esac
mkdir -p "$root"
if [[ "${4:-}" != --locked ]]; then
    exec /usr/bin/lockf -k -t 0 "$root/.$backend.lock" /bin/bash "$resources/install_voice_pack.sh" "$backend" "$root" "$operation" --locked
fi

destination="$root/$backend"
progress_file="$root/.$backend.progress"
rm -f -- "$progress_file" "$progress_file.tmp"
if [[ "$operation" == --remove ]]; then
    rm -rf -- "$destination"
    exit 0
fi

exec 3>&1
exec > "$root/.$backend.install.log" 2>&1
trap '' PIPE
phase() {
    if printf '%s\n' "$1" > "$progress_file.tmp"; then
        mv -f "$progress_file.tmp" "$progress_file" || true
    fi
    printf '%s\n' "$1" >&3 || true
}
download_percent() { phase "download $1"; }

if [[ "$backend" == silero ]]; then
    case "$operation" in
        install-ru) required=(v5_6_ru.pt) ;;
        install-en) required=(v3_en.pt) ;;
        *) required=(v5_6_ru.pt v3_en.pt) ;;
    esac
elif [[ "$backend" == terattsv2 ]]; then
    required=()
    while read -r hash size path; do required+=("$path"); done < "$resources/terattsv2.files"
elif [[ "$backend" == xtts-v2 ]]; then
    required=(config.json vocab.json model.safetensors)
elif $cloning; then
    required=(vocab.txt model.safetensors vocos/config.yaml vocos/pytorch_model.bin teratts_ruaccent.py
        ruaccent/nn/nn_omograph/turbo3.1/model.onnx)
elif [[ "$backend" == kokoro ]]; then
    required=(kokoro-v1.0.int8.onnx voices-v1.0.bin)
elif [[ "$backend" == piper ]]; then
    required=(runtime-ready)
elif [[ "$backend" == voxcpm2 ]]; then
    required=(model/config.json model/model.safetensors model/tokenizer.json)
elif [[ "$backend" == fish-s2-pro ]]; then
    required=(model/config.json model/model.safetensors model/codec.safetensors model/tokenizer.json model/tokenizer_config.json)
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

if complete "$destination"; then
    if [[ "$backend" != silero || "$operation" == install || -f "$destination/.single-language" || ( -s "$destination/v5_6_ru.pt" && -s "$destination/v3_en.pt" ) ]]; then exit 0; fi
fi
staging="$root/.$backend.download"
mkdir -p "$staging"
bootstrap="$(mktemp -d "$root/.$backend.setup.XXXXXX")"
trap 'rm -rf "$bootstrap"; rm -f -- "$progress_file" "$progress_file.tmp"' EXIT

download_verified() {
    local url="$1" path="$2" expected="$3" size="${4:-0}" completed="${5:-0}" total="${6:-0}"
    local part="$path.part" pid bytes percent last=-1
    local curl_args=(-q --fail --location --silent --show-error --retry 2 --connect-timeout 20
        --speed-limit 1024 --speed-time 45 --max-time 900 --output "$part" "$url")
    if [[ -f "$path" ]] && checksum_matches "$path" "$expected"; then return; fi
    if (( total > 0 )); then
        # A previous attempt's partial file is replaced by curl, so exclude it from the count.
        : > "$part"
        /usr/bin/curl "${curl_args[@]}" &
        pid=$!
        while kill -0 "$pid" 2>/dev/null; do
            bytes=$(/usr/bin/stat -f %z "$part" 2>/dev/null || true)
            bytes=${bytes:-0}
            (( bytes <= size )) || bytes=$size
            percent=$((100 * (completed + bytes) / total))
            (( percent < 100 )) || percent=99
            if (( percent != last )); then
                download_percent "$percent"
                last=$percent
            fi
            sleep 0.25
        done
        wait "$pid" || return "$?"
    else
        /usr/bin/curl "${curl_args[@]}"
    fi
    checksum_matches "$part" "$expected" || { echo "Checksum mismatch for $url"; return 1; }
    mv -f "$part" "$path"
}

# Gigabyte files outlast a dropped connection, so keep the partial file and continue from it.
download_large() {
    local url="$1" path="$2" expected="$3" size="$4" completed="$5" total="$6"
    local part="$path.part" pid bytes percent last=-1 attempt
    if [[ -f "$path" ]] && checksum_matches "$path" "$expected"; then return; fi
    for attempt in 1 2 3 4 5 6; do
        bytes=$(/usr/bin/stat -f %z "$part" 2>/dev/null || echo 0)
        (( bytes < size )) || break
        /usr/bin/curl -q --fail --location --silent --show-error --connect-timeout 20 \
            --speed-limit 1024 --speed-time 45 --continue-at - --output "$part" "$url" &
        pid=$!
        while kill -0 "$pid" 2>/dev/null; do
            bytes=$(/usr/bin/stat -f %z "$part" 2>/dev/null || echo 0)
            percent=$((100 * (completed + bytes) / total))
            (( percent < 100 )) || percent=99
            if (( percent != last )); then
                download_percent "$percent"
                last=$percent
            fi
            sleep 0.25
        done
        if wait "$pid"; then break; fi
        echo "Attempt $attempt stopped at $bytes of $size bytes for $url"
        sleep 2
    done
    checksum_matches "$part" "$expected" || {
        bytes=$(/usr/bin/stat -f %z "$part" 2>/dev/null || echo 0)
        # Keep an unfinished file for the next installation. A full-size mismatch can't be resumed.
        (( bytes < size )) || rm -f -- "$part"
        echo "Incomplete download or checksum mismatch for $url"
        return 1
    }
    mv -f "$part" "$path"
}

cloning_weights() {
    local pack hash size source path donor total completed=0
    total=$(awk -v pack="$backend" '$1 == pack {n+=$3} END {print n}' "$resources/cloning.files")
    while read -r pack hash size source path; do
        [[ "$pack" == "$backend" ]] || continue
        mkdir -p "$(dirname "$staging/$path")"
        if [[ "$path" == model.pt* && -s "$staging/model.safetensors" ]]; then
            completed=$((completed + size))
            continue
        fi
        if (( size > 1000000 )) && [[ ! -f "$staging/$path" ]]; then
            # Share the stress models and vocoder with a pack that already has the same files.
            for donor in terattsv2 f5-tts-ru espeech; do
                [[ "$donor" != "$backend" && -f "$root/$donor/$path" ]] || continue
                checksum_matches "$root/$donor/$path" "$hash" || continue
                cp -c "$root/$donor/$path" "$staging/$path" || cp "$root/$donor/$path" "$staging/$path"
                break
            done
        fi
        download_large "https://huggingface.co/$source" "$staging/$path" "$hash" "$size" "$completed" "$total"
        completed=$((completed + size))
    done < "$resources/cloning.files"
    download_percent 100
}

checksum_matches() {
    [[ "$(/usr/bin/shasum -a 256 "$1" | /usr/bin/cut -d ' ' -f 1)" == "$2" ]]
}

silero_weights() {
    local folder="$1" upstream='https://models.silero.ai/models/tts'
    local ru_size=147664410 en_size=57194546
    if [[ "$operation" == install-en ]]; then ru_size=0; fi
    if [[ "$operation" == install-ru ]]; then en_size=0; fi
    local total=$((ru_size + en_size))
    if (( ru_size )); then
        download_verified "$upstream/ru/v5_6_ru.pt" "$folder/v5_6_ru.pt" \
            04cc9b1d08ce38bcaa9d02c488d80d3e6806d17f7eaa7c95982f36a3cbf50b2e "$ru_size" 0 "$total"
    fi
    if (( en_size )); then
        download_verified "$upstream/en/v3_en.pt" "$folder/v3_en.pt" \
            02b71034d9f13bc4001195017bac9db1c6bb6115e03fea52983e8abcff13b665 "$en_size" "$ru_size" "$total"
    fi
    download_percent 100
}

verify_single() {
    # Normal startup loads and synthesizes a warm-up for the sole model in this folder.
    "$1" -I -B "$resources/silero_worker.py" "$2" </dev/null | grep -q '"ready":true'
}

phase preparing
if [[ "$backend" == silero && -f "$destination/.single-language" && -x "$destination/venv/bin/python" ]]; then
    # Reuse PyTorch when adding the second language. Publish only a verified model.
    if [[ -s "$destination/v5_6_ru.pt" ]]; then operation=install-en
    elif [[ -s "$destination/v3_en.pt" ]]; then operation=install-ru
    fi
    if [[ "$operation" != install ]]; then
        phase weights
        silero_weights "$bootstrap"
        phase verifying
        verify_single "$destination/venv/bin/python" "$bootstrap"
        mv -f "$bootstrap"/*.pt "$destination/"
        exit 0
    fi
fi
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
if [[ "$backend" == terattsv2 ]]; then
    "$uv" --no-config pip install --python "$python" \
        'numpy==2.5.5' 'onnxruntime==1.32.0' 'transformers==5.24.1' 'num2words==0.5.14'
    phase weights
    upstream='https://huggingface.co/TeraSpace/TeraTTSv2/resolve/4c3bf2eb99c148cb657af10bd3bf717befb714c8'
    total=$(awk '{n+=$2} END {print n}' "$resources/terattsv2.files")
    completed=0
    while read -r hash size path; do
        mkdir -p "$(dirname "$staging/$path")"
        download_verified "$upstream/$path" "$staging/$path" "$hash" "$size" "$completed" "$total"
        completed=$((completed + size))
    done < "$resources/terattsv2.files"
    download_percent 100
elif $cloning; then
    packages=('torch==2.16.0' 'torchaudio==2.11.1' 'transformers==4.57.6' 'safetensors==0.8.0' 'soundfile==0.14.0'
        'num2words==0.5.14')
    if [[ "$backend" == xtts-v2 ]]; then
        packages+=('coqui-tts==0.29.0' 'torchcodec==1.0.0')
    else
        packages+=('vocos==0.1.0' 'torchdiffeq==0.2.5' 'x-transformers==2.35.27' 'librosa==1.0.1' 'matplotlib==3.11.2'
            'pydub==0.25.1' 'pypinyin==0.56.0' 'rjieba==0.2.2' 'onnxruntime==1.32.0')
        # The upstream package also lists its web interface and training tools.
        "$uv" --no-config pip install --python "$python" --compile-bytecode --no-deps 'f5-tts==1.2.1'
    fi
    # The worker runs without writing bytecode. Compiling it here keeps every later start short.
    "$uv" --no-config pip install --python "$python" --compile-bytecode "${packages[@]}"
    phase weights
    cloning_weights
elif [[ "$backend" == silero ]]; then
    "$uv" --no-config pip install --python "$python" --only-binary :all: 'torch==2.15.0'
    phase weights
    silero_weights "$staging"
elif [[ "$backend" == kokoro ]]; then
    "$uv" --no-config pip install --python "$python" --only-binary :all: 'kokoro-onnx==0.6.1'
    phase weights
    upstream='https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0'
    model_size=92361271
    voices_size=28214398
    total=$((model_size + voices_size))
    download_verified "$upstream/kokoro-v1.0.int8.onnx" "$staging/kokoro-v1.0.int8.onnx" \
        6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb "$model_size" 0 "$total"
    download_verified "$upstream/voices-v1.0.bin" "$staging/voices-v1.0.bin" \
        bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d "$voices_size" "$model_size" "$total"
    download_percent 100
elif [[ "$backend" != piper ]]; then
    if [[ "$backend" == fish-s2-pro ]]; then
        repository="mlx-community/fish-audio-s2-pro-8bit"
        revision="c8d4481b3f7cbfe64d855c8b7cda7739502fc3ff"
    elif [[ "$backend" == voxcpm2 ]]; then
        repository="mlx-community/VoxCPM2-4bit"
        revision="dc9e5c187858da5f4a13dc4c247e297339216381"
    elif [[ "$backend" == qwen-design ]]; then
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
        "$python" -I -B - "$staging" "$repository" "$revision" "$progress_file" <<'PY'
from pathlib import Path
import os
import sys
from huggingface_hub import snapshot_download
from huggingface_hub.utils import tqdm

progress_file = Path(sys.argv[4])
progress_tmp = progress_file.with_suffix(".progress.tmp")

def report(percent):
    line = f"download {percent}\n"
    try:
        progress_tmp.write_text(line, encoding="ascii")
        progress_tmp.replace(progress_file)
    except OSError as error:
        print(f"Could not save model download progress: {error}", file=sys.stderr)
    try:
        os.write(3, line.encode("ascii"))
    except BrokenPipeError:
        pass

options = dict(repo_id=sys.argv[2], revision=sys.argv[3], local_dir=Path(sys.argv[1]) / "model",
               allow_patterns=["*.json", "*.txt", "*.safetensors"], max_workers=4)
try:
    files = snapshot_download(**options, dry_run=True)
    total = sum(file.file_size for file in files if file.will_download)
except Exception as error:
    # Progress metadata is optional. Still let the downloader handle retries and cached files.
    print(f"Could not determine model download size: {error}", file=sys.stderr)
    total = 0

class DownloadProgress(tqdm):
    def __init__(self, *args, name=None, **kwargs):
        # This snapshot counter includes resumed HTTP bytes and excludes files already cached.
        self.tracks_bytes = name == "huggingface_hub.snapshot_download" and kwargs.get("unit") == "B"
        self.last_percent = None
        kwargs["disable"] = False
        super().__init__(*args, name=name, **kwargs)

    def display(self, *args, **kwargs):
        if self.tracks_bytes and total:
            percent = max(0, min(99, int(self.n) * 100 // total))
            if percent != self.last_percent:
                report(percent)
                self.last_percent = percent

snapshot_download(**options, tqdm_class=DownloadProgress)
report(100)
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
if $cloning && [[ ! -s "$staging/model.safetensors" ]]; then
    "$python" -I -B "$resources/cloning_worker.py" "$staging" "$backend" convert
fi
if $cloning; then rm -f -- "$staging/model.pt" "$staging/model.pth"; fi
complete "$staging"
if [[ "$backend" == silero ]]; then
    if [[ "$operation" == install ]]; then
        "$python" -I -B "$resources/silero_worker.py" "$staging" --verify </dev/null >/dev/null
    else
        # A cancelled bilingual download may have left a second, unverified model.
        if [[ "$operation" == install-ru ]]; then rm -f "$staging/v3_en.pt"; else rm -f "$staging/v5_6_ru.pt"; fi
        verify_single "$python" "$staging"
        touch "$staging/.single-language"
    fi
elif $cloning; then
    "$python" -I -B "$resources/cloning_worker.py" "$staging" "$backend" </dev/null >/dev/null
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
