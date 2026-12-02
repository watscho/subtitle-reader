"""Re-create the real 5 Hz recording excerpts and input-quality variants from existing region crops."""
import argparse
import pathlib
import subprocess


def frames(directory):
    return sorted(f for f in directory.iterdir() if f.suffix.lower() in {'.jpg', '.png'})


def make_clip(root, scene, files):
    dest = root/scene/'frames'
    dest.mkdir(parents=True, exist_ok=True)
    for i, original in enumerate(files):
        target = dest/(f'{i:04d}'+original.suffix.lower())
        if not target.exists():
            target.symlink_to(original.resolve())


def variants(root, scene):
    files = frames(root/scene/'frames')
    size = subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'v:0',
                                    '-show_entries', 'stream=width,height', '-of', 'csv=p=0:s=x', str(files[0])])
    width, height = map(int, size.decode().split('x'))
    compressed = root/(scene+'-compressed')/'frames'
    burst = root/(scene+'-switch')/'frames'
    severe = root/(scene+'-severe')/'frames'
    compressed.mkdir(parents=True, exist_ok=True)
    burst.mkdir(parents=True, exist_ok=True)
    severe.mkdir(parents=True, exist_ok=True)
    for i, f in enumerate(files):
        ff = ['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', str(f), '-vf']
        small = 'scale=trunc(iw*0.52/2)*2:trunc(ih*0.52/2)*2:flags=area'
        subprocess.run(ff+[small, '-q:v', '14', '-pix_fmt', 'yuvj420p', str(compressed/f'{i:04d}.jpg')], check=True)
        small_severe = 'scale=trunc(iw*0.32/2)*2:trunc(ih*0.32/2)*2:flags=area'
        subprocess.run(ff+[small_severe, '-q:v', '25', '-pix_fmt', 'yuvj420p', str(severe/f'{i:04d}.jpg')], check=True)
        if len(files)//3 <= i < 2*len(files)//3:
            effect = f'scale=iw*0.52:ih*0.52:flags=area,scale={width}:{height}:flags=bilinear'
            subprocess.run(ff+[effect, '-q:v', '18', '-pix_fmt', 'yuvj420p', str(burst/f'{i:04d}.jpg')], check=True)
        else:
            target = burst/(f'{i:04d}'+f.suffix)
            if not target.exists():
                target.symlink_to(f.resolve())


def make_stress(root, files):
    dest = root/'stress'/'frames'
    dest.mkdir(parents=True, exist_ok=True)
    for i, original in enumerate(files[:300]):
        output = dest/f'{i:04d}.jpg'
        if 100 <= i < 200 or i >= 200 and i % 25 < 10:
            scale = 'scale=1300:264:flags=area'
            if i >= 200:
                scale += ',scale=2500:510:flags=bilinear'
            subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', str(original),
                            '-vf', scale, '-q:v', '14', '-pix_fmt', 'yuvj420p', str(output)], check=True)
        elif not output.exists():
            output.symlink_to(original.resolve())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=pathlib.Path)
    for arg in ['driving', 'backstage', 'party', 'driving_hud', 'investment']:
        parser.add_argument(arg, type=pathlib.Path, help='source directory of sequential cropped frames')
    args = parser.parse_args()
    clips = {'development': frames(args.driving)[:50], 'heldout': frames(args.backstage)[:56],
             'party': frames(args.party)[:55], 'investment': frames(args.investment)[:60]}
    for name, sequence in clips.items():
        make_clip(args.out, name, sequence)
        variants(args.out, name)
    make_stress(args.out, frames(args.party))
    make_clip(args.out, 'negative', frames(args.driving_hud)[269:295]+frames(args.party)[424:455])
