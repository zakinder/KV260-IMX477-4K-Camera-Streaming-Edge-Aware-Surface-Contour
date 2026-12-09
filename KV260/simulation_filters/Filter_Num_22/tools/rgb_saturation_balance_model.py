"""Reference for the Q4.12 saturation/vibrance stage in rgb_image_balance."""
import numpy as np


def luma_and_span(a):
    rgb = a.astype(np.int32)
    y = (77*rgb[...,0] + 150*rgb[...,1] + 29*rgb[...,2]) >> 8
    span = rgb.max(axis=2) - rgb.min(axis=2)
    return rgb, y, span


def estimate(a, target=45, minimum=3072, maximum=6144):
    _, y, span = luma_and_span(a)
    valid = (y >= 16) & (y <= 239)
    mean = int(span[valid].sum(dtype=np.int64)) // max(1, np.count_nonzero(valid))
    return max(minimum, min(maximum, (target << 12)//max(1, mean)))


def apply(a, gain, vibrance=32, dark_shift=6, skin_keep=8, maximum=8192, shadow_chroma=False):
    rgb, y, span = luma_and_span(a)
    r, g, b = rgb[...,0], rgb[...,1], rgb[...,2]
    boost = gain + (vibrance*(255-span) >> 4) - 4096
    skin = (r > g) & (g > b) & (span >= 20) & (span <= 140) & (r-g >= span//4)
    boost = np.where(skin, (boost*skin_keep) >> 4, boost)
    boost = np.where(y < (1 << dark_shift), (boost*y) >> dark_shift, boost)
    scale = np.clip(4096+boost, 0, maximum)
    if shadow_chroma:
        keep = np.clip(np.maximum(16 + (y - 64), 16 + 2*(span - 16)), 16, 64)
        scale = (scale*keep + 32) >> 6
    chroma = ((rgb - y[...,None])*scale[...,None] + 2048) >> 12
    return np.clip(y[...,None] + chroma, 0, 255).astype(np.uint8)
