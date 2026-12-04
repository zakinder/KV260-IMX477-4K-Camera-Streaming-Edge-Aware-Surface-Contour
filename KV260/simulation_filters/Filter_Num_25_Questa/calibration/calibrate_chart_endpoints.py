"""Evaluate near-neutral endpoint cutoffs against two independent chart rasters.

Usage: python calibrate_chart_endpoints.py ORIGINALS_DIR REFERENCE_DIR_OR_ZIP

Reports changes in exact decoded RGB matches and mean absolute channel error
from varying just the neutral thresholds. The baseline is the analytic chart
palette in Filter_Num_11 at 45f1cfb. NumPy, Pillow and SciPy are required.
"""
import argparse
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

import numpy as np
from PIL import Image
from scipy.ndimage import convolve1d


def color_roundtrip(rgb):
    r, g, b = rgb.astype(np.int32).transpose(2, 0, 1)
    y = (19595*r + 38470*g + 7471*b + 32768) >> 16
    cb = (-11059*r - 21709*g + 32768*b + 32767) >> 16
    cr = (32768*r - 27439*g - 5329*b + 32767) >> 16
    return np.stack((y + ((91881*cr + 32768) >> 16),
                     y + ((-22554*cb - 46802*cr + 32768) >> 16),
                     y + ((116130*cb + 32768) >> 16)), axis=-1).clip(0, 255)


def chart_features(rgb):
    """Evaluate the two existing chart smoothing stages up to the quantizer."""
    weights = np.array([1, 4, 6, 4, 1])
    center = rgb.astype(np.int32)
    lum = (center @ [1, 2, 1] + 2) // 4
    wsum = convolve1d(convolve1d(lum, weights, axis=1, mode="nearest"),
                      weights, axis=0, mode="nearest")
    avg = (wsum + 128) // 256
    grade = ((np.where(abs(avg-lum) <= 2, avg, lum) + 8) // 17) * 17
    midpoint = color_roundtrip(np.clip(center + (grade-lum)[..., None], 0, 255))
    height, width = lum.shape
    padded = np.pad(midpoint, ((4, 4), (4, 4), (0, 0)), mode="edge")
    weighted = np.zeros_like(midpoint)
    total = np.zeros((height, width, 1), dtype=np.int32)
    for row, wy in enumerate(weights):
        for col, wx in enumerate(weights):
            src = padded[2*row:2*row+height, 2*col:2*col+width]
            keep = (abs(src-midpoint).max(axis=-1) <= 24)[..., None]
            weight = wy * wx * keep
            weighted += src * weight
            total += weight
    filtered = (weighted + total // 2) // total
    return np.ptp(filtered, axis=-1), filtered @ [1, 2, 1]


def score_candidates(number, originals, references):
    files = [p for p in originals.iterdir() if p.name.lower() == f"pic{number}.jpg"]
    if len(files) != 1:
        raise ValueError(f"Expected one PIC{number} source JPEG, found {len(files)}")
    with Image.open(files[0]) as image:
        spread, lum4 = chart_features(np.asarray(image.convert("RGB")))
    name = f"PIC{number}_filtered.jpg"
    if references.is_file():
        with ZipFile(references) as f:
            ref = BytesIO(f.read(name))
    else:
        ref = references / name
    with Image.open(ref) as im:
        target = np.asarray(im.convert("RGB")).astype(np.int16)

    # All candidate changes are within the zero-chroma range. Exact and MAE
    # deltas outside the selected support are identically zero.
    support = (spread <= 12) & ((lum4 <= 60) | (lum4 >= 960))
    c, y = spread[support], lum4[support]
    target = target[support]
    baseline = 40 + 24 * ((y + 102) // 136)
    baseline_error = abs(target - baseline[:, None]).sum(axis=1)
    baseline_exact = (baseline_error == 0).sum()
    result = {}
    for cutoff in range(13):
        for limit in range(9, 16):
            dark = (c <= cutoff) & (y <= 4*limit)
            light = (c <= cutoff) & (y >= 4*(255-limit))
            output = np.where(dark, 40, np.where(light, 232, baseline))
            err = abs(target - output[:, None]).sum(axis=1)
            result[cutoff, limit] = (int((err == 0).sum() - baseline_exact),
                                     float((baseline_error-err).sum() / (3*spread.size)))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("originals", type=Path)
    parser.add_argument("references", type=Path)
    args = parser.parse_args()
    runs = [score_candidates(i, args.originals, args.references) for i in (11, 12)]
    def show(label, pair):
        a,b = runs[0][pair],runs[1][pair]
        print(f"{label:17} max span {pair[0]:2d} limit {pair[1]:2d}   "
              f"gained exact pixels {a[0]:5d} / {b[0]:5d}, "
              f"RGB MAE reduction {a[1]:.6f} / {b[1]:.6f}")
    for i, ds in enumerate(runs, 11):
        best = max(ds, key=lambda pair: (ds[pair][0], ds[pair][1], -pair[0], -pair[1]))
        show(f"PIC{i} fit", best)
    best = max(runs[0],key=lambda pair: (min(r[pair][0] for r in runs),sum(r[pair][0] for r in runs),-pair[0],-pair[1]))
    show("maximin exact", best)
    show("selected", (2, 10))
