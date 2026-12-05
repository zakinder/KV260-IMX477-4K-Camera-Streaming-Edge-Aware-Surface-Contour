"""Fit bounded per-level decision ROMs from a balanced frame and aligned artwork."""
import numpy as np
from sklearn.tree import DecisionTreeRegressor

from fit_matte_grade import holdout_mask
from matte_model import _cross_pass
from surface_detail import DEPTH, LEAF, capacity, detail_features, rom_name


def fit(balanced, target, palette, output):
    train = ~holdout_mask(balanced.shape[:2])
    samples = detail_features(_cross_pass(_cross_pass(balanced)))[train]
    colors = target[train].astype(np.int32)
    model = DecisionTreeRegressor(max_depth=DEPTH, min_samples_leaf=5, random_state=1)
    model.fit(samples, colors)
    tree = model.tree_
    leaves = model.apply(samples)
    # R-2G+B separates rosy accents from the ochre family at similar brightness.
    hue = colors[:, 0] - 2*colors[:, 1] + colors[:, 2]
    costs = []
    for color in palette.astype(np.int32):
        hue_error = np.abs(hue - (color[0] - 2*color[1] + color[2]))
        error = np.abs(colors-color).sum(axis=1) + hue_error
        costs.append(np.bincount(leaves, weights=error, minlength=tree.node_count))
    costs = np.stack(costs, axis=1)
    for node in reversed(range(tree.node_count)):
        left, right = tree.children_left[node], tree.children_right[node]
        if left >= 0:
            costs[node] = costs[left] + costs[right]
    slots = costs.argmin(axis=1) + 1

    output.mkdir(parents=True, exist_ok=True)
    nodes = np.array([0], dtype=int)
    for level in range(DEPTH + 1):
        if level == DEPTH:
            words = np.ones(capacity(level), dtype=int)
            words[:len(nodes)] = slots[nodes]
            np.savetxt(output / rom_name(level), words, fmt="%02X")
            break
        words = np.full(capacity(level), LEAF | 1, dtype=int)
        words[:len(nodes)] = LEAF | slots[nodes]
        branches = np.flatnonzero(tree.children_left[nodes] >= 0)
        limit = capacity(level + 1) // 2
        if len(branches) > limit:
            parents = nodes[branches]
            # Keep the splits that reduce the palette reconstruction error most.
            left, right = tree.children_left[parents], tree.children_right[parents]
            gain = costs[parents].min(1) - costs[left].min(1) - costs[right].min(1)
            branches = np.sort(branches[np.argsort(-gain, kind="stable")[:limit]])
        parents = nodes[branches]
        threshold = np.floor(tree.threshold[parents]).astype(int) + 512
        words[branches] = (np.arange(len(parents)) << 15) | (tree.feature[parents] << 10) | threshold
        np.savetxt(output / rom_name(level), words, fmt="%07X")
        nodes = np.column_stack((tree.children_left[parents], tree.children_right[parents])).ravel()
