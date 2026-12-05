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


def strand_features(spatial, base):
    luma = (spatial.astype(np.int32) @ [77, 150, 29]) >> 8
    # Replicate borders. Each slice uses only earlier columns and lines.
    h, w = luma.shape
    padded = np.pad(luma, ((5, 0), (4, 0)), mode="edge")

    def tap(lines, columns):
        return padded[5-lines:5-lines+h, 4-columns:4-columns+w]

    center = tap(3, 2)
    near = tap(3, 1)
    ridges = [center - np.maximum(tap(3-dy, 2-dx), tap(3+dy, 2+dx))
              for dx, dy in ((2, 0), (0, 2), (2, 2), (2, -2))]
    return np.dstack((near, tap(2, 0), tap(4, 0), center, base[..., 3]-near,
                      *ridges, np.maximum.reduce(ridges),
                      near-base[..., 6], near-base[..., 9]))


def detail_features(spatial, strands=False):
    base = features(spatial)
    original = np.dstack((base,
                          base[..., :3] - base[..., 9:12],
                          base[..., :3] - base[..., 18:21],
                          base[..., 9:12] - base[..., 18:21],
                          base[..., 1] - base[..., 2],
                          base[..., 3] - base[..., 15]))
    return np.dstack((original, strand_features(spatial, base))) if strands else original


def classify(spatial, directory):
    inputs = detail_features(spatial, strands=True)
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
        feature = ((word >> 10) & 31) | ((word >> 27) << 5)
        if np.any(feature >= inputs.shape[-1]):
            raise ValueError(f"Invalid detail feature at level {level}")
        value = np.take_along_axis(inputs, feature[..., None], axis=2)[..., 0]
        address = np.where(slot != 0, 0, 2*((word >> 15) & 2047) + (value > (word & 1023)-512))
