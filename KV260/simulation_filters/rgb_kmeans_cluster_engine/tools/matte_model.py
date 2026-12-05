"""Bit-exact PIC4 matte spatial conditioner, grade ROM and palette model."""
from functools import lru_cache
from pathlib import Path

import numpy as np

ROM_DIR = Path(__file__).resolve().parents[1] / "rtl" / "matte"


def _cross_pass(rgb):
    """Replicated borders, same-surface axial taps, rounded divide by eight."""
    h, w = rgb.shape[:2]
    center = rgb.astype(np.int16)
    pad = np.pad(center, ((1, 1), (1, 1), (0, 0)), mode="edge")
    total = 4 * center + 4
    for y, x in ((0, 1), (2, 1), (1, 0), (1, 2)):
        tap = pad[y:y+h, x:x+w]
        accept = np.max(np.abs(tap-center), axis=2, keepdims=True) <= 16
        total += np.where(accept, tap, center)
    return (total >> 3).astype(np.uint8)


def matte_address(rgb):
    red, green, blue = np.moveaxis(_cross_pass(_cross_pass(rgb)).astype(np.int32), 2, 0)
    luma_bin = (red + 2 * green + blue) >> 5
    rg_bin = np.clip((red - green + 8) >> 1, 0, 31)
    gb_bin = np.clip((green - blue + 12) >> 1, 0, 31)
    return (luma_bin << 10) | (rg_bin << 5) | gb_bin


@lru_cache(maxsize=1)
def _roms():
    def words(name):
        return np.asarray([int(s, 16) for s in (ROM_DIR / name).read_text().split()], np.int32)
    palette = words("matte_palette.hex")
    colors = ((palette[:, None] >> np.array([16, 8, 0])) & 255).astype(np.uint8)
    return words("matte_class_map.hex"), colors


def matte_frame(rgb):
    """Predict the RGB888 input to the existing clustering engine."""
    grade, colors = _roms()
    word = grade[matte_address(rgb)]
    skin = word >> 15 != 0
    rgb5 = (word[..., None] >> np.array([10, 5, 0])) & 31
    rgb8 = ((rgb5 << 3) | (rgb5 >> 2)).astype(np.uint8)
    rgb8[skin] = colors[(word[skin] & 7) - 1]
    return rgb8


def cluster_slots(conditioned, colors=None):
    """Match the integer square-root distance and lowest-slot tie priority."""
    if colors is None:
        _, colors = _roms()
    pixels = conditioned.astype(np.int32)
    best = np.full(pixels.shape[:2], 1024, dtype=np.int32)
    slots = np.zeros(best.shape, dtype=np.uint8)
    for i, color in enumerate(colors):
        error = pixels - color
        distance = np.sqrt(np.sum(error*error, axis=-1)).astype(np.int32)
        improve = distance < best
        slots[improve] = i + 1
        best[improve] = distance[improve]
    return slots


def clustered_frame(conditioned):
    _, colors = _roms()
    return colors[cluster_slots(conditioned, colors) - 1]
