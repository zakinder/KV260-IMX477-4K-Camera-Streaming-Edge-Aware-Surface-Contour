"""Fit bounded per-level decision ROMs from a balanced frame and aligned artwork."""
import numpy as np
from sklearn.tree import DecisionTreeRegressor

from fit_matte_grade import holdout_mask
from matte_model import _cross_pass
from surface_detail import DEPTH, LEAF, capacity, detail_features, rom_name, decision_roms


def fit(balanced, target, palette, output, focus=None):
    train = ~holdout_mask(balanced.shape[:2])
    samples = detail_features(_cross_pass(_cross_pass(balanced)), strands=focus is not None)[train]
    colors = target[train].astype(np.int32)
    weights = None
    if focus is not None:
        from scipy.ndimage import gaussian_filter
        if focus.shape != train.shape:
            raise ValueError("Focus mask dimensions must match the balanced frame")
        y = (target.astype(np.int32) @ [77, 150, 29]) >> 8
        # Exclude held-out reference pixels even from the local mean.
        mass = gaussian_filter(train.astype(float), 2)
        local = gaussian_filter(np.where(train, y, 0.0), 2) / np.maximum(mass, 1e-12)
        relief = np.minimum(np.abs(y-local)/18.0, 1.0)
        emphasis = focus[train].astype(float) / 255
        weights = 1 + 11*emphasis*(0.6 + 0.4*relief[train])
        contrast = np.clip((y-local)[train]/15.0, -1.0, 1.0)
        luminance = y[train]
        warmth = colors[:, 0] - colors[:, 2]
    leaf_size = 3 if focus is not None else 5
    model = DecisionTreeRegressor(max_depth=DEPTH, min_samples_leaf=leaf_size, random_state=1)
    model.fit(samples, colors, sample_weight=weights)
    tree = model.tree_
    leaves = model.apply(samples)
    # R-2G+B separates rosy accents from the ochre family at similar brightness.
    hue = colors[:, 0] - 2*colors[:, 1] + colors[:, 2]
    costs = []
    for color in palette.astype(np.int32):
        hue_error = np.abs(hue - (color[0] - 2*color[1] + color[2]))
        error = np.abs(colors-color).sum(axis=1) + hue_error
        if weights is not None:
            # Penalize flattening a locally bright strand or filling its dark flank.
            delta = luminance - ((color @ [77, 150, 29]) >> 8)
            flattened = np.maximum(contrast * delta, 0)
            missed_light = np.maximum(contrast, 0) * np.maximum(delta, 0)
            warm_error = np.abs(warmth - (color[0]-color[2]))
            error = weights * (error + emphasis*(4*flattened + 2*missed_light + 0.5*warm_error))
        costs.append(np.bincount(leaves, weights=error, minlength=tree.node_count))
    costs = np.stack(costs, axis=1)
    output.mkdir(parents=True, exist_ok=True)
    for level, words in decision_roms(tree, costs, 0, capacity):
        np.savetxt(output / rom_name(level), words, fmt="%02X" if level == DEPTH else "%07X")
