"""Integer reference for the base and regional RGB residual tables."""
from pathlib import Path

import numpy as np

ROM = Path(__file__).resolve().parents[1] / "rtl/image_balance/reference_balance.hex"
REGION_ROM = ROM.with_name("regional_balance.hex")
SHAPE = (17, 9, 9)
REGION_SHAPE = (17, 17, 9)


def tetrahedron(position, shape):
    """Return four corner addresses and integer weights summing to 16."""
    stride = np.array([shape[1]*shape[2], shape[2], 1], dtype=np.int32)
    diagonal = int(stride.sum())
    cell = np.minimum(position >> 4, np.array(shape, dtype=np.int32) - 2)
    fraction = position - (cell << 4)
    order = np.argsort(-fraction, axis=-1, kind="stable")
    high, mid, low = np.moveaxis(np.take_along_axis(fraction, order, -1), -1, 0)
    weight = np.stack([16-high, high-mid, mid-low, low], axis=-1)
    base = cell @ stride
    step = stride[order]
    index = np.stack([base, base+step[..., 0], base+diagonal-step[..., 2], base+diagonal], axis=-1)
    return index, weight


def luma(rgb):
    r, g, b = np.moveaxis(rgb.astype(np.int32), -1, 0)
    return (77*r + 150*g + 29*b + 128) >> 8


def corners(rgb):
    r, g, b = np.moveaxis(rgb.astype(np.int32), -1, 0)
    u = np.clip(r - g + 32, 0, 64) * 2
    v = np.clip(g - b + 32, 0, 64) * 2
    return tetrahedron(np.stack([luma(rgb), u, v], axis=-1), SHAPE)


def region_corners(rgb, region_y, region_rb):
    rb = np.clip(region_rb.astype(np.int32)-112, 0, 64) * 2
    return tetrahedron(np.stack([luma(rgb), region_y, rb], axis=-1), REGION_SHAPE)


def read_table(path, shape):
    data = np.frombuffer(bytes.fromhex(path.read_text()), dtype=np.uint8)
    return data.reshape(int(np.prod(shape)), 3).astype(np.int32) - 128


def add_residual(rgb, table, index, weight):
    delta = ((table[index] * weight[..., None]).sum(axis=-2) + 8) >> 4
    return np.clip(rgb + delta, 0, 255).astype(np.uint8)


def apply(rgb, region=None):
    base = read_table(ROM, SHAPE)
    if region is not None:
        region_y, region_rb = region
        area = read_table(REGION_ROM, REGION_SHAPE)
    output = np.empty_like(rgb, dtype=np.uint8)
    for y in range(0, len(rgb), 32):
        sl = slice(y, y+32)
        strip = rgb[sl]
        color = add_residual(strip, base, *corners(strip))
        if region is not None:
            color = add_residual(color, area, *region_corners(strip, region_y[sl], region_rb[sl]))
        output[sl] = color
    return output
