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
    return _address(_cross_pass(_cross_pass(rgb)))


def _address(spatial):
    red, green, blue = np.moveaxis(spatial.astype(np.int32), 2, 0)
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


def _apply_sclera(spatial, graded, colors, regions):
    """Map low-chroma source pixels inside tracked scleral lobes to neutral slots."""
    h, w = graded.shape[:2]
    yy, xx = np.ogrid[:h, :w]
    margin = np.full((h, w), -1, dtype=np.int32)
    for x0, y0, x1, y1 in regions:
        if x0 >= x1 or y0 >= y1:
            continue
        # A small diagonal taper follows the lid. Clip the taper to the
        # supplied half-open rectangle so the effect stays inside its bounds.
        dx = np.minimum(xx - x0, x1 - 1 - xx)
        dy = np.minimum(yy - y0, y1 - 1 - yy)
        skew = (xx - ((x0 + x1) >> 1)) >> 2
        dy = np.minimum(dy, np.minimum(yy - y0 - skew, y1 - 1 + skew - yy))
        corner = min(x1 - x0, y1 - y0) >> 2
        aperture = np.minimum(np.minimum(dx, dy), dx + dy - corner)
        margin = np.maximum(margin, aperture)

    r, g, b = np.moveaxis(spatial.astype(np.int32), 2, 0)
    y = (r + 2 * g + b) >> 2
    rg, gb = r - g, g - b
    accept = ((margin >= 0) & (y >= 43) & (y <= 91) & (np.abs(rg) <= 19)
              & (np.abs(gb) <= 9) & (r - b <= 24))
    level = 1 + (y >= 48).astype(np.int32) + (y >= 53)
    level += (y >= 54) & (rg <= 3) & (np.abs(gb) <= 3)
    level -= rg >= 14
    level -= margin < max(1, (3*w + 480) // 960)
    level -= margin < max(1, (w + 480) // 960)
    # The existing palette uses one-based neutral slots 12, 13, 15, 16, 17.
    neutral = colors[np.array([11, 12, 14, 15, 16])[np.clip(level, 0, 4)]]
    accept &= neutral.sum(axis=2) >= graded.sum(axis=2) + 32
    graded[accept] = neutral[accept]


def matte_frame(rgb, eye_regions=()):
    """Predict the RGB888 input to the existing clustering engine."""
    grade, colors = _roms()
    spatial = _cross_pass(_cross_pass(rgb))
    word = grade[_address(spatial)]
    skin = word >> 15 != 0
    rgb5 = (word[..., None] >> np.array([10, 5, 0])) & 31
    rgb8 = ((rgb5 << 3) | (rgb5 >> 2)).astype(np.uint8)
    rgb8[skin] = colors[(word[skin] & 7) - 1]
    if eye_regions:
        _apply_sclera(spatial, rgb8, colors, eye_regions)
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
