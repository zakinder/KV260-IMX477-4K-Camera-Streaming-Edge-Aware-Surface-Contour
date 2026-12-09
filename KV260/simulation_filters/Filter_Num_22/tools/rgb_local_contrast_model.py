"""Bit-accurate reference model of rgb_local_contrast.sv (single-frame tile means).
usage: python rgb_local_contrast_model.py in.bmp out.png [in.hex]
       [--detail=6] [--equal=4] [--mid=128] [--limit=32]
Also prints the software register values for the image size."""
import sys, numpy as np
from PIL import Image
TX, TY = 16, 8
def regs(W, H):
    tw, th = -(-W//TX), -(-H//TY); return tw, th, 65536//tw, 65536//th
def scalar_tile_means(values):
    """Measure a single component on the RTL tile grid."""
    h, w = values.shape
    _, _, inv_w, inv_h = regs(w, h)
    x = np.minimum((np.arange(w)*inv_w) >> 16, TX-1)
    y = np.minimum((np.arange(h)*inv_h) >> 16, TY-1)
    index = (TX*y[:, None] + x).ravel()
    counts = np.bincount(index, minlength=TX*TY)
    sums = np.bincount(index, weights=values.ravel(), minlength=TX*TY).astype(np.int64)
    return (sums // np.maximum(counts, 1)).reshape(TY, TX).astype(np.int32)


def tile_means(a):
    rgb = a.astype(np.int32)
    return scalar_tile_means((77*rgb[...,0] + 150*rgb[...,1] + 29*rgb[...,2]) >> 8)


def warmth_means(a):
    return scalar_tile_means(np.clip(128 + a[...,0].astype(np.int16) - a[...,2], 0, 255))


def grid_coords(length, tile_extent, inverse, tile_count):
    relative = np.maximum(np.arange(length, dtype=np.int32) - tile_extent//2, 0)
    fixed = relative * inverse
    left = np.minimum(fixed >> 16, tile_count-1)
    right = np.minimum(left+1, tile_count-1)
    fraction = np.where(left == right, 0, (fixed >> 8) & 255)
    return left, right, fraction


def interpolate(mean, h, w):
    tw, th, inv_w, inv_h = regs(w, h)
    x0, x1, fx = grid_coords(w, tw, inv_w, TX)
    y0, y1, fy = grid_coords(h, th, inv_h, TY)
    rows = mean[:,x0]*(256-fx) + mean[:,x1]*fx
    return (rows[y0]*(256-fy[:,None]) + rows[y1]*fy[:,None] + 32768) >> 16


def apply(a, mean, detail=6, equal=4, mid=128, limit=32):
    local = interpolate(mean, *a.shape[:2])
    rgb = a.astype(np.int32)
    luma = (77*rgb[...,0] + 150*rgb[...,1] + 29*rgb[...,2]) >> 8
    delta = (((luma-local)*detail) >> 4) + (((mid-local)*equal) >> 4)
    return np.clip(rgb + np.clip(delta, -limit, limit)[...,None], 0, 255).astype(np.uint8)


def run(a, detail=6, equal=4, mid=128, limit=32):
    mean = tile_means(a)
    return apply(a, mean, detail, equal, mid, limit), mean
if __name__ == "__main__":
    kw = {k[2:].split('=')[0]: int(k.split('=')[1]) for k in sys.argv if k.startswith('--')}
    args = [x for x in sys.argv[1:] if not x.startswith('--')]
    a = np.asarray(Image.open(args[0]).convert('RGB')); H, W, _ = a.shape
    print("cfg_tile_w=%d cfg_tile_h=%d cfg_inv_tw=%d cfg_inv_th=%d" % regs(W, H))
    o, m = run(a, **kw); print("tile mean luma range: %d..%d" % (m.min(), m.max()))
    Image.fromarray(o).save(args[1])
    if len(args) > 2: open(args[2], 'w').write(''.join('%02X%02X%02X\n' % tuple(p) for p in a.reshape(-1,3)))
