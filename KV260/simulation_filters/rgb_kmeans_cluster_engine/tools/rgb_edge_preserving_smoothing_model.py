"""Bit-accurate reference model of rgb_edge_preserving_smoothing.sv
usage: python rgb_edge_preserving_smoothing_model.py in.bmp out.png [in.hex] [--passes=3] [--range_shift=3]"""
import sys, numpy as np
from PIL import Image
WS = np.array([1,2,1, 2,4,2, 1,2,1])
RECIP = np.array([0] + [(65536 + i//2)//i for i in range(1, 257)], np.int64)
def bilateral_pass(a, rshift):
    # All products use the RTL reciprocal table. Work in strips so previews
    # and full-resolution images use the same arithmetic with bounded storage.
    height, width = a.shape[:2]
    pad = np.pad(a, ((1,1),(1,1),(0,0)), mode='edge')
    out = np.empty(a.shape, np.uint8)
    for y in range(0, height, 64):
        end = min(y+64, height)
        center = a[y:end].astype(np.int16)
        weight_sum = np.zeros(center.shape[:2], np.int32)
        rgb_sum = np.zeros(center.shape, np.int32)
        for i, spatial in enumerate(WS):
            dy, dx = divmod(i, 3)
            neighbor = pad[y+dy:end+dy, dx:dx+width]
            distance = np.abs(neighbor - center).sum(axis=2, dtype=np.int32)
            weight = np.maximum(16 - (distance >> rshift), 0) * int(spatial)
            weight_sum += weight
            rgb_sum += weight[...,None] * neighbor
        out[y:end] = np.minimum(255, (rgb_sum*RECIP[weight_sum][...,None] + 32768) >> 16)
    return out


def run(a, passes=3, range_shift=3):
    for _ in range(passes):
        a = bilateral_pass(a, range_shift)
    return a
if __name__ == "__main__":
    kw = {k[2:].split('=')[0]: int(k.split('=')[1]) for k in sys.argv if k.startswith('--')}
    args = [x for x in sys.argv[1:] if not x.startswith('--')]
    a = np.asarray(Image.open(args[0]).convert('RGB')); Image.fromarray(run(a, **kw)).save(args[1])
    if len(args) > 2: open(args[2], 'w').write(''.join('%02X%02X%02X\n' % tuple(p) for p in a.reshape(-1,3)))
