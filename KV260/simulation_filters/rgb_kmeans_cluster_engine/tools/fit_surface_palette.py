"""Calibrate the optional local surface palette from an aligned image pair."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

from fit_matte_grade import holdout_mask
from matte_model import _cross_pass
from surface_palette import surface_address


def fit(frame, reference, palette):
    shape = (64, 32, 16, 8)
    sigma = (.7, .48, .5, .65)
    train = ~holdout_mask(frame.shape[:2])
    address = surface_address(_cross_pass(_cross_pass(frame)))[train]
    target = reference[train].astype(np.int16)

    def neighborhood(values=None):
        counts = np.bincount(address, weights=values, minlength=np.prod(shape))
        return gaussian_filter(counts.astype(float).reshape(shape), sigma, mode="constant").ravel()

    best_cost = np.full(np.prod(shape), np.inf)
    slots = np.zeros(best_cost.size, np.uint8)
    for index, color in enumerate(palette, start=1):
        cost = neighborhood(np.abs(target - color).mean(axis=1))
        better = cost < best_cost
        slots[better] = index
        best_cost[better] = cost[better]
    slots[neighborhood() < .85] = 0
    return slots


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("balanced", "reference", "palette", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    colors = [bytes.fromhex(line) for line in args.palette.read_text().splitlines()]
    if len(colors) != 30 or any(len(c) != 3 for c in colors):
        parser.error("Expected 30 RGB888 palette entries")
    with Image.open(args.balanced) as src, Image.open(args.reference) as ref:
        frame = np.asarray(src.convert("RGB"))
        target = np.asarray(ref.convert("RGB").resize(src.size, Image.Resampling.LANCZOS))
    slots = fit(frame, target, np.array([list(c) for c in colors], dtype=np.int16))
    np.savetxt(args.output, slots, fmt="%02X")
