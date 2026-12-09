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
def _roms(directory=ROM_DIR):
    def words(name):
        return np.asarray([int(s, 16) for s in (directory / name).read_text().split()], np.int32)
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
    _lift_neutral(graded, colors, accept, level)


def _lift_neutral(graded, colors, accept, level):
    # The existing palette uses one-based neutral slots 12, 13, 15, 16, 17.
    neutral = colors[np.array([11, 12, 14, 15, 16])[np.clip(level, 0, 4)]]
    accept &= neutral.sum(axis=2) >= graded.sum(axis=2) + 32
    graded[accept] = neutral[accept]


def _apply_apertures(spatial, graded, colors, apertures, warm_mask=0, *, return_tiers=False):
    """A tracked scleral lobe has four pairs of left/right lid landmarks.

    The first and last rows are inclusive. The other two lie at one-third
    and two-thirds of the height. Round each interpolated x to nearest pixel.
    """
    h, w = graded.shape[:2]
    rows, cols = np.ogrid[:h, :w]
    selected = np.full((h, w), -1, dtype=np.int8)
    shade_cap = np.zeros_like(selected)
    warm_lobe = np.zeros_like(selected, dtype=bool)
    lower_third = np.zeros_like(warm_lobe)
    feather1 = max(1, (w + 480) // 960)
    feather3 = max(1, (3*w + 480) // 960)
    for lane, (y0, y1, *knots, cap) in enumerate(apertures):
        height = y1 - y0
        if height <= 0:
            continue
        edges = np.asarray(knots, dtype=np.int32).reshape(4, 2)
        if np.any(edges[:, 1] < edges[:, 0]):
            continue
        step = np.clip(3*(rows-y0), 0, 3*height)
        k = np.minimum(step // height, 2)
        frac = step - k * height
        left, right = [
            (edge[k]*(height-frac) + edge[k+1]*frac + height//2) // height
            for edge in edges.T
        ]
        margin = np.minimum(np.minimum(cols-left, right-cols),
                            np.minimum(rows-y0, y1-rows))
        tier = ((margin >= 0).astype(np.int8) + (margin >= feather1)
                + (margin >= feather3)) - 1
        better = tier > selected
        selected[better] = tier[better]
        shade_cap[better] = cap
        warm_lobe[better] = bool(warm_mask & (1 << lane))
        np.copyto(lower_third, k == 2, where=better)

    r, g, b = np.moveaxis(spatial.astype(np.int32), 2, 0)
    y = (r + 2*g + b) >> 2
    rg = r - g
    accept = ((selected >= 0) & (y >= 34) & (y <= 95)
              & (np.abs(rg) <= 32) & (np.abs(g-b) <= 18) & (r-b <= 44))
    level = 2 + (y >= 43).astype(np.int32) + (y >= 54) + (y >= 62)
    level -= rg >= 17
    level -= 2 - selected + shade_cap
    level = np.clip(level, 0, 4)
    level = np.where(warm_lobe & ~lower_third, np.minimum(level, 3), level)
    warm_edge = warm_lobe & lower_third & (selected < 2) & (rg >= 12)
    slots = np.where(warm_edge, np.array([24, 25, 26, 26, 26])[level],
                     np.array([11, 12, 14, 15, 16])[level])
    target = colors[slots]
    accept &= target.sum(axis=2) >= graded.sum(axis=2) + 32
    graded[accept] = target[accept]
    return selected if return_tiers else selected >= 0


def _apply_catchlights(first, spatial, graded, colors, regions, sclera):
    """Lift measured compact highlights within whole-iris tracking bounds."""
    h, w = spatial.shape[:2]
    y, x = np.ogrid[:h, :w]
    spacing = max(1, (w+480)//960)
    inside = np.zeros((h, w), bool)
    for x0, y0, x1, y1 in regions:
        inside |= (x>=x0) & (x<x1) & (y>=y0) & (y<y1)
    green = first[...,1].astype(np.int16)
    diag = [np.roll(green, (dy,dx), (0,1)) for dy,dx in ((1,1),(1,-1),(-1,1),(-1,-1))]
    nw, ne, sw, se = diag
    peak = (4*green >= nw+ne+sw+se+4) & (((green>nw)&(green>se)) | ((green>ne)&(green>sw)))
    r,g,b = np.moveaxis(spatial.astype(np.int16), 2, 0)
    luma = (r+2*g+b) >> 2
    back = sum(np.roll(luma, i*spacing, axis=1) for i in (4,5,6,7)) >> 2
    delta = luma-back
    eligible = (inside & ~sclera & (x>=7*spacing) & (x<w-1) & (y>0) & (y<h-1) &
                peak & (delta>=9) & (luma>=36) & (luma<=74) &
                (np.ptp(spatial,axis=2)<=4) & (np.max(graded,axis=2)<=66))
    slot = np.where(delta>=12, 14, np.where(delta>=10, 12, 11))
    target = colors[slot]
    eligible &= target.sum(axis=2) >= graded.sum(axis=2)+32
    graded[eligible] = target[eligible]


def matte_frame(rgb, eye_regions=(), eye_apertures=(), iris_regions=(), eye_warm_mask=0, surface_grade=False, rom_directory=ROM_DIR):
    """Predict the RGB888 input to the existing clustering engine."""
    grade, colors = _roms(rom_directory)
    first = _cross_pass(rgb)
    spatial = _cross_pass(first)
    word = grade[_address(spatial)]
    skin = word > 0x8000
    rgb5 = (word[..., None] >> np.array([10, 5, 0])) & 31
    rgb8 = ((rgb5 << 3) | (rgb5 >> 2)).astype(np.uint8)
    passthrough = word == 0x8000
    rgb8[passthrough] = spatial[passthrough]
    rgb8[skin] = colors[(word[skin] & 7) - 1]
    if eye_apertures:
        tiers = _apply_apertures(spatial, rgb8, colors, eye_apertures, eye_warm_mask, return_tiers=True)
        sclera = tiers >= 0
        if iris_regions:
            _apply_catchlights(first, spatial, rgb8, colors, iris_regions, sclera)
    elif eye_regions:
        _apply_sclera(spatial, rgb8, colors, eye_regions)
    if surface_grade:
        if surface_grade in (2, 3):
            if surface_grade == 3:
                from tools.surface_detail import classify_with_eye_mask
                slots, eye_detail = classify_with_eye_mask(spatial, rom_directory, eye_apertures)
                if eye_apertures:
                    # The calibrated surface grade supplies the rim and lower lid.
                    # Keep the existing neutral lift in the scleral core.
                    sclera &= ~eye_detail | (tiers == 2)
            else:
                from tools.surface_bands import classify
                slots = classify(spatial, rom_directory)
        else:
            from tools.surface_palette import surface_address
            table = np.loadtxt(rom_directory / "matte_surface.hex", dtype=np.int32,
                           converters=lambda value: int(value, 16))
            slots = table[surface_address(spatial)]
        use = slots != 0
        yy, xx = np.ogrid[:use.shape[0], :use.shape[1]]
        for x0, y0, x1, y1 in (iris_regions if eye_apertures else eye_regions):
            dx, dy = (x1-x0)//2, (y1-y0)//2
            use &= ~((xx>=x0-dx) & (xx<x1+dx) & (yy>=y0-dy) & (yy<y1+dy))
        if eye_apertures:
            # Protect the source-qualified part of the selected aperture.
            r, g, b = spatial.astype(np.int32).transpose(2, 0, 1)
            luma = (r+2*g+b) >> 2
            use &= ~(sclera & (luma>=34) & (luma<=95) & (np.abs(r-g)<=32)
                     & (np.abs(g-b)<=18) & (r-b<=44))
        rgb8[use] = colors[slots[use]-1]
        if surface_grade in (2, 3):
            from tools.surface_bands import median_bands
            rgb8 = median_bands(rgb8, use)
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
