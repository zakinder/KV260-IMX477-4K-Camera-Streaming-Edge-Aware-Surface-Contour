"""Integer reference for the RGB888 tetrahedral reference grade."""
from pathlib import Path

import numpy as np

ROM = Path(__file__).resolve().parents[1] / "rtl/image_balance/reference_balance.hex"
SHAPE = (17, 9, 9)
STRIDES = np.array([81, 9, 1], dtype=np.int32)


def corners(rgb):
    r, g, b = np.moveaxis(rgb.astype(np.int32), -1, 0)
    y = (77*r + 150*g + 29*b + 128) >> 8
    u = np.clip(r - g + 32, 0, 64) * 2
    v = np.clip(g - b + 32, 0, 64) * 2
    position = np.stack([y, u, v], axis=-1)
    cell = np.minimum(position >> 4, np.array(SHAPE, dtype=np.int32) - 2)
    fraction = position - (cell << 4)
    order = np.argsort(-fraction, axis=-1, kind="stable")
    high, mid, low = np.moveaxis(np.take_along_axis(fraction, order, -1), -1, 0)
    weight = np.stack([16-high, high-mid, mid-low, low], axis=-1)
    base = cell @ STRIDES
    step = STRIDES[order]
    index = np.stack([base, base+step[..., 0], base+91-step[..., 2], base+91], axis=-1)
    return index, weight


def apply(rgb):
    table = np.frombuffer(bytes.fromhex(ROM.read_text()), dtype=np.uint8)
    table = table.reshape(17*9*9, 3).astype(np.int32) - 128
    output = np.empty_like(rgb, dtype=np.uint8)
    for y in range(0, len(rgb), 32):
        strip = rgb[y:y+32]
        index, weight = corners(strip)
        delta = ((table[index] * weight[..., None]).sum(axis=-2) + 8) >> 4
        output[y:y+32] = np.clip(strip + delta, 0, 255)
    return output
