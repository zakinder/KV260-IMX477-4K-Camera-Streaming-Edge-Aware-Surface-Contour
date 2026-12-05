"""Fit the 15-level palette selector from a registered balanced/reference pair."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from sklearn.tree import DecisionTreeRegressor

from fit_matte_grade import holdout_mask
from matte_model import _cross_pass
from surface_bands import DEPTH, features, rom_name


def fit(balanced, target, palette, output):
    train = ~holdout_mask(balanced.shape[:2])
    inputs = features(_cross_pass(_cross_pass(balanced)))[train]
    colors = target[train].astype(np.int16)
    estimator = DecisionTreeRegressor(max_depth=DEPTH, min_samples_leaf=16, random_state=1)
    estimator.fit(inputs, colors)
    tree = estimator.tree_
    leaves = estimator.apply(inputs)
    costs = [np.bincount(leaves, weights=np.abs(colors-c).mean(axis=1), minlength=tree.node_count)
             for c in palette]
    slot = np.argmin(costs, axis=0) + 1
    output.mkdir(parents=True, exist_ok=True)
    nodes = np.array([0])
    for level in range(DEPTH+1):
        if level == DEPTH:
            np.savetxt(output/rom_name(level), slot[nodes], fmt="%02X")
            break
        terminal = tree.children_left[nodes] < 0
        # An early leaf repeats on both branches until the final palette lookup.
        feature = np.where(terminal, 0, tree.feature[nodes])
        threshold = np.where(terminal, 0, np.floor(tree.threshold[nodes]).astype(int))
        words = (feature << 10) | (threshold + 512)
        np.savetxt(output/rom_name(level), words, fmt="%04X")
        nodes = np.stack((np.where(terminal,nodes,tree.children_left[nodes]),
                          np.where(terminal,nodes,tree.children_right[nodes])), axis=1).ravel()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("balanced", "reference", "palette", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--detail", action="store_true", help="fit the compact surface-detail ROMs")
    parser.add_argument("--strand-focus", type=Path, metavar="MASK",
                        help="fit strand-sensitive detail features using a grayscale calibration mask")
    args = parser.parse_args()
    if args.strand_focus and not args.detail:
        parser.error("--strand-focus requires --detail")
    colors = [bytes.fromhex(line) for line in args.palette.read_text().splitlines()]
    if len(colors) != 30 or any(len(c) != 3 for c in colors):
        parser.error("Expected 30 RGB888 palette entries")
    with Image.open(args.balanced) as src, Image.open(args.reference) as ref:
        frame = np.asarray(src.convert("RGB"))
        target = np.asarray(ref.convert("RGB").resize(src.size, Image.Resampling.LANCZOS))
    palette = np.array([list(c) for c in colors])
    if args.detail:
        from fit_surface_detail import fit as fit_detail
        focus = None
        if args.strand_focus:
            with Image.open(args.strand_focus) as mask:
                focus = np.asarray(mask.convert("L"))
        fit_detail(frame, target, palette, args.output, focus)
    else:
        fit(frame, target, palette, args.output)
