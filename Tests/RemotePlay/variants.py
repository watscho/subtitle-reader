"""Generate paired development stimuli from already cropped 5 Hz frames. Requires FFmpeg and NumPy."""
import argparse
import pathlib
import subprocess

import numpy as np


def clahe(image):
    """Clip tile histograms and interpolate the four nearest luminance maps."""
    rgb = image.astype(np.float32)
    luma = (rgb @ np.array([0.299, 0.587, 0.114], dtype=np.float32)).astype(np.uint8)
    height, width = luma.shape
    tile = 48
    maps = []
    for y in range(0, height, tile):
        row = []
        for x in range(0, width, tile):
            patch = luma[y:y + tile, x:x + tile]
            histogram = np.bincount(patch.ravel(), minlength=256)
            limit = max(1, round(2 * patch.size / 256))
            clipped = np.minimum(histogram, limit)
            excess = patch.size - clipped.sum()
            clipped += excess // 256
            remainder = int(excess % 256)
            if remainder:
                clipped[np.arange(remainder) * 256 // remainder] += 1
            row.append(255 * clipped.cumsum() / patch.size)
        maps.append(row)
    maps = np.array(maps)
    yy, xx = np.indices(luma.shape)
    yy = np.clip((yy + .5) / tile - .5, 0, len(maps) - 1)
    xx = np.clip((xx + .5) / tile - .5, 0, maps.shape[1] - 1)
    y, x = yy.astype(int), xx.astype(int)
    yn, xn = np.minimum(y + 1, len(maps) - 1), np.minimum(x + 1, maps.shape[1] - 1)
    dy, dx = yy - y, xx - x
    values = (maps[y, x, luma] * (1 - dx) + maps[y, xn, luma] * dx) * (1 - dy)
    values += (maps[yn, x, luma] * (1 - dx) + maps[yn, xn, luma] * dx) * dy
    return np.clip(rgb + .65 * (values - luma)[:, :, None], 0, 255).astype(np.uint8)


def text_mask(image):
    """Lift likely light or saturated lettering while retaining the dark outline."""
    rgb = image.astype(np.float32) / 255
    luma = rgb @ np.array([.299, .587, .114], dtype=np.float32)
    chroma = rgb.max(axis=2) - rgb.min(axis=2)

    def smooth(a, b, values):
        t = np.clip((values - a) / (b - a), 0, 1)
        return t * t * (3 - 2 * t)

    ink = np.maximum(smooth(.35, .82, luma), smooth(.10, .45, chroma) * smooth(.22, .62, luma))[:, :, None]
    out = rgb * (.8 + .2 * ink) + (1 - rgb) * (.12 * ink)
    return np.clip(255 * out, 0, 255).astype(np.uint8)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=pathlib.Path, help='directory containing sequential numbered JPG/PNG crops')
    parser.add_argument('output', type=pathlib.Path)
    args = parser.parse_args()
    files = sorted(p for p in args.source.iterdir() if p.suffix.lower() in ['.png', '.jpg'])
    first = files[0]
    inputs = ['-framerate', '5', '-start_number', str(int(first.stem)), '-i',
              str(first.with_name('%0' + str(len(first.stem)) + 'd' + first.suffix))]
    common = ['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y']
    filters = {
        'identity': 'null',  # Control for FFmpeg decode and lossless re-encoding.
        'mask': "curves=all='0/0 .22/.12 .55/.64 .85/.94 1/1'",
        'sharp': 'unsharp=5:5:0.6:5:5:0',
        'chroma': 'chromanr=thres=12:sizew=3:sizeh=3',
        'lanczos': 'scale=iw*1.5:ih*1.5:flags=lanczos',
        'invert': 'negate',
    }
    for name, effect in filters.items():
        dest = args.output / name / 'frames'
        dest.mkdir(parents=True, exist_ok=True)
        subprocess.run(common + inputs + ['-vf', effect, '-start_number', '0', str(dest / '%04d.png')], check=True)

    # Compute past-only blends. Reset on a large change in the bright edge pattern.
    size = subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'v:0',
                                    '-show_entries', 'stream=width,height', '-of', 'csv=p=0:s=x', str(first)])
    width, height = map(int, size.decode().split('x'))
    dests = {key: args.output / key / 'frames' for key in ['clahe', 'median', 'weighted', 'color-mask']}
    for path in dests.values():
        path.mkdir(parents=True, exist_ok=True)
    with subprocess.Popen(common + inputs + ['-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], stdout=subprocess.PIPE) as reader:
        history = []
        old_edges = None
        for index in range(len(files)):
            data = reader.stdout.read(width * height * 3)
            frame = np.frombuffer(data, np.uint8).reshape((height, width, 3))
            lum = frame[:, :, 1].astype(np.int16)
            edges = (lum[:, 2:] - lum[:, :-2]) > 25
            union = np.count_nonzero(edges | old_edges) if old_edges is not None else 0
            if union == 0 or np.count_nonzero(edges & old_edges) / union < .6:
                history.clear()
            history = (history + [frame])[-3:]
            old_edges = edges
            median, weighted = frame, frame
            if len(history) == 3:
                median = np.median(history, axis=0).astype(np.uint8)
                weighted = np.average(history, axis=0, weights=[1, 2, 5]).astype(np.uint8)
            for key, image in [('clahe', clahe(frame)), ('color-mask', text_mask(frame)), ('median', median), ('weighted', weighted)]:
                # PPM is lossless and read directly by ImageIO.
                with (dests[key] / ('%04d.ppm' % index)).open('wb') as out:
                    out.write(('P6\n%d %d\n255\n' % (width, height)).encode())
                    out.write(image.tobytes())
        if reader.wait() != 0:
            raise RuntimeError('frame decode failed')

    combined = args.output / 'weighted-mask' / 'frames'
    combined.mkdir(parents=True, exist_ok=True)
    subprocess.run(common + ['-i', str(dests['weighted'] / '%04d.ppm'), '-vf', filters['mask'],
                             '-start_number', '0', str(combined / '%04d.png')], check=True)


if __name__ == '__main__':
    main()
