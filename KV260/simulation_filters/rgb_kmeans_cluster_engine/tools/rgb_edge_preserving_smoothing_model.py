"""Bit-accurate reference model of rgb_edge_preserving_smoothing.sv
usage: python rgb_edge_preserving_smoothing_model.py in.bmp out.png [in.hex] [--passes=3] [--range_shift=3]"""
import sys, numpy as np
from PIL import Image
WS = np.array([1,2,1, 2,4,2, 1,2,1])
RECIP = np.array([0] + [(65536 + i//2)//i for i in range(1, 257)], np.int64)
def surface_weight(rgb):
    """Q3 confidence for a muted, nearly green surface in corrected RGB888."""
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    # Fade out toward warm skin, strong colour, blue objects and clipping.
    return np.clip(np.minimum.reduce((22 - (r-g), 20 + (r-g), 56 - (g-b), 10 + (g-b),
                                      g - 4, 252 - g)), 0, 8)


def bilateral_pass(a, rshift, green_surfaces=False):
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
        votes = np.zeros_like(weight_sum) if green_surfaces else None
        for i, spatial in enumerate(WS):
            dy, dx = divmod(i, 3)
            neighbor = pad[y+dy:end+dy, dx:dx+width]
            distance = np.abs(neighbor - center).sum(axis=2, dtype=np.int32)
            if green_surfaces:
                tap = neighbor.astype(np.int16)
                votes += ((distance <= 48) & (surface_weight(tap) >= 4)
                          & (np.maximum(tap[..., 0], tap[..., 1]) > tap[..., 2]))
            weight = np.maximum(16 - (distance >> rshift), 0) * int(spatial)
            weight_sum += weight
            rgb_sum += weight[...,None] * neighbor
        filtered = np.minimum(255, (rgb_sum*RECIP[weight_sum][...,None] + 32768) >> 16)
        if green_surfaces:
            r, g, b = filtered.transpose(2, 0, 1)
            weight = np.where(votes >= 5, surface_weight(filtered), 0)
            # Roughly luma-neutral R/G redistribution. Use a two-code
            # target at each boundary; keep larger existing separations intact.
            delta = (np.maximum(0, r - g + 2) * weight + 4) >> 3
            green_up = (delta + 1) // 3
            r = np.maximum(0, r - delta + green_up)
            g = np.minimum(255, g + green_up)
            b = b - ((np.maximum(0, b - r + 2) * weight + 4) >> 3)
            filtered = np.stack((r, g, np.maximum(0, b)), axis=2)
        out[y:end] = filtered
    return out


def run(a, passes=3, range_shift=3, green_surfaces=False):
    for i in range(passes):
        a = bilateral_pass(a, range_shift, green_surfaces and i == 2)
    return a
if __name__ == "__main__":
    kw = {k[2:].split('=')[0]: int(k.split('=')[1]) for k in sys.argv if k.startswith('--')}
    args = [x for x in sys.argv[1:] if not x.startswith('--')]
    a = np.asarray(Image.open(args[0]).convert('RGB')); Image.fromarray(run(a, **kw)).save(args[1])
    if len(args) > 2: open(args[2], 'w').write(''.join('%02X%02X%02X\n' % tuple(p) for p in a.reshape(-1,3)))
