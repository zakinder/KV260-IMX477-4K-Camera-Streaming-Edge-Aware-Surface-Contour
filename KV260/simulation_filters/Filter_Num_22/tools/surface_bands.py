"""Local features and fixed-point inference for the optional surface-band profile."""
from pathlib import Path

import numpy as np

try:
    from .surface_palette import _smooth_axis
except ImportError:
    from surface_palette import _smooth_axis

DEPTH = 15


def rom_name(level):
    return f"surface_bands_{level:02d}.hex"


def _average_axis(samples, axis, shift):
    rows = np.swapaxes(samples, 0, axis)
    result = np.empty_like(rows)
    state = rows[0] * 16
    result[0] = rows[0]
    for i in range(1, len(rows)):
        state += (rows[i] * 16 - state) >> shift
        result[i] = (state + 8) >> 4
    return np.swapaxes(result, 0, axis)


def _average(samples, shift):
    horizontal = _average_axis(samples, 1, shift)
    return _average_axis(horizontal, 0, shift)


def _channels(rgb):
    r, g, b = rgb.transpose(2, 0, 1)
    return [(r+2*g+b) >> 2, r-g, g-b]


def features(spatial):
    rgb = spatial.astype(np.int32)
    source = _channels(rgb)
    y = source[0]
    fast = np.dstack((rgb, y))
    fast = _channels(_smooth_axis(_smooth_axis(fast, 1), 0)[:, :, :3])
    medium = _channels(_average(rgb, 3))
    horizontal = _average_axis(rgb, 1, 5)
    broad = _channels(_average_axis(horizontal, 0, 5))
    surround = _channels(_average(rgb, 7))
    texture = _average(np.abs(np.diff(y, axis=1, prepend=y[:, :1])), 3)
    return np.stack([*fast, *source, *medium, *broad, texture,
                     y-medium[0], medium[0]-broad[0],
                     *_channels(horizontal), *surround], axis=-1)


def classify(spatial, rom_directory):
    inputs = features(spatial)
    path = np.zeros(inputs.shape[:2], dtype=np.int32)
    for level in range(DEPTH+1):
        rom = np.loadtxt(Path(rom_directory)/rom_name(level), dtype=np.int32,
                         converters=lambda value: int(value, 16), ndmin=1)
        if len(rom) != 1 << level:
            raise ValueError(f"Invalid surface-band ROM length at level {level}")
        node = rom[path]
        if level == DEPTH:
            if np.any((node < 1) | (node > 30)):
                raise ValueError("Surface-band leaves must select a valid palette slot")
            return node
        selector = node >> 10
        threshold = (node & 1023) - 512
        value = np.take_along_axis(inputs, selector[:, :, None], axis=2)[:, :, 0]
        path = 2*path + (value > threshold)


def median_bands(rgb, use):
    """Select an existing color from the 3x3 neighborhood of each surface pixel."""
    h, w = use.shape
    padded = np.pad(rgb, ((1, 1), (1, 1), (0, 0)), mode="edge")
    allowed = np.pad(use, 1, mode="edge")

    def median3(a, b, c):
        ya, yb, yc = [(im.astype(np.int32) @ [77, 150, 29]) >> 8 for im in (a, b, c)]
        middle_b = ((ya <= yb) & (yb <= yc)) | ((yc <= yb) & (yb <= ya))
        middle_a = ((yb <= ya) & (ya <= yc)) | ((yc <= ya) & (ya <= yb))
        return np.where(middle_b[..., None], b, np.where(middle_a[..., None], a, c))

    rows = []
    for j in range(3):
        neighbors = [np.where(allowed[j:j+h, i:i+w, None], padded[j:j+h, i:i+w], rgb)
                     for i in range(3)]
        rows.append(median3(*neighbors))
    return np.where(use[..., None], median3(*rows), rgb)
