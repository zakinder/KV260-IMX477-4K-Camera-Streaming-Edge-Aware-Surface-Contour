"""Build one chart DUT, stream both charts without reset, compare committed BMPs."""
from pathlib import Path
import subprocess

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]


def main():
    build = ROOT / 'build' / 'runtime_charts'
    build.mkdir(parents=True, exist_ok=True)
    top = 'axis_chart_runtime'
    subprocess.run(['verilator', '--cc', '--exe', '--build', '-j', '2',
                    '--top-module', top, '-Irtl', '--Mdir', str(build),
                    f'rtl/{top}.sv', str(ROOT / 'tb/chart_runtime.cpp')], cwd=ROOT, check=True)
    command = [str(build / f'V{top}')]
    for n in (11, 12):
        with Image.open(ROOT / f'images/PIC{n}.jpg') as image:
            rgb = image.convert('RGB')
        source = build / f'PIC{n}.rgb'
        source.write_bytes(rgb.tobytes())
        command.extend([str(rgb.width), str(rgb.height), str(source), str(build / f'out{n}.rgb')])
    subprocess.run(command, check=True)
    for n in (11, 12):
        actual = (build / f'out{n}.rgb').read_bytes()
        with Image.open(ROOT / f'results/PIC{n}_filtered.bmp') as image:
            expected = image.convert('RGB')
        if actual != expected.tobytes():
            raise RuntimeError(f'PIC{n} differs from the committed BMP')
        print(f'PIC{n}: {expected.width * expected.height} pixels exact')


if __name__ == '__main__':
    main()
