"""Packed 20-level selector for fine surface transitions."""
from pathlib import Path

import numpy as np

try:
    from .surface_bands import features
except ImportError:
    from surface_bands import features

DEPTH = 20
ADDRESS_BITS = 12
LEAF = 1 << 26


def rom_name(level):
    return f"surface_detail_{level:02d}.hex"


def capacity(level):
    return 1 << min(level, ADDRESS_BITS)


def detail_features(spatial):
    base = features(spatial)
    return np.dstack((base,
                      base[..., :3] - base[..., 9:12],
                      base[..., :3] - base[..., 18:21],
                      base[..., 9:12] - base[..., 18:21],
                      base[..., 1] - base[..., 2],
                      base[..., 3] - base[..., 15]))


def classify(spatial, directory):
    inputs = detail_features(spatial)
    address = np.zeros(spatial.shape[:2], dtype=np.int32)
    slot = np.zeros_like(address)
    for level in range(DEPTH + 1):
        table = np.loadtxt(Path(directory) / rom_name(level), dtype=np.int32,
                           converters=lambda word: int(word, 16), ndmin=1)
        if len(table) != capacity(level):
            raise ValueError(f"Invalid detail ROM length at level {level}")
        word = table[address]
        if level == DEPTH:
            slot = np.where(slot == 0, word, slot)
            if np.any((slot < 1) | (slot > 30)):
                raise ValueError("Invalid detail palette slot")
            return slot
        terminal = (word & LEAF) != 0
        slot = np.where((slot == 0) & terminal, word & 31, slot)
        feature = (word >> 10) & 31
        value = np.take_along_axis(inputs, feature[..., None], axis=2)[..., 0]
        address = np.where(slot != 0, 0, 2*(word >> 15) + (value > (word & 1023)-512))
