"""Fit a small color-decision tree inside each first-stage portrait region."""
import numpy as np
from sklearn.tree import DecisionTreeRegressor


def representative(rgb):
    """Pick an observed color using mean absolute error and exact RGB frequency."""
    codes, counts = np.unique(rgb.astype(np.int32) @ [65536, 256, 1], return_counts=True)
    if len(codes) == 1:
        return int(codes[0])
    candidates = ((codes[:, None] >> [16, 8, 0]) & 255).astype(np.int16)
    histogram = np.stack([np.bincount(channel, minlength=256) for channel in rgb.T])
    levels = np.arange(256)
    mass = histogram.cumsum(axis=1)
    moments = (histogram * levels).cumsum(axis=1)
    error = 2 * (levels * mass - moments) + moments[:, -1, None] - len(rgb) * levels
    cost = error[np.arange(3), candidates].sum(axis=1) / 3 - 52 * counts
    return int(codes[np.argmin(cost)])


def fit_region(x, y, depth):
    if len(y) < 64 or depth == 0 or np.ptp(y, axis=0).max() < 3:
        return representative(y)
    packed = y.astype(np.int32) @ [65536, 256, 1]
    codes, frequency = np.unique(packed, return_counts=True)
    common = codes[np.argsort(-frequency, kind="stable")[:4]]
    # In addition to RGB error, reward splits that separate common flat colors.
    objective = np.column_stack((y, 42 * (packed[:, None] == common)))
    tree = DecisionTreeRegressor(max_depth=depth, min_samples_leaf=max(16, min(len(y)//12, 32)),
                                 random_state=41)
    tree.fit(x, objective)
    leaves = tree.apply(x)
    nodes = tree.tree_

    def branch(index):
        if nodes.children_left[index] < 0:
            return representative(y[leaves == index])
        left = branch(nodes.children_left[index])
        right = branch(nodes.children_right[index])
        if left == right:
            return left
        return int(nodes.feature[index]), int(np.floor(nodes.threshold[index])), left, right

    return branch(0)


def fit_refinements(tree, x, y, depth=3):
    """Return a split or a color at each adequately populated first-stage leaf."""
    # sklearn accepts float32. Convert one chunk at a time so fitting larger
    # calibration sets only retains a single int16 copy of the descriptors.
    assignment = np.empty(len(x), dtype=np.int32)
    for begin in range(0, len(x), 65536):
        end = min(begin + 65536, len(x))
        assignment[begin:end] = tree.apply(x[begin:end].astype(np.float32))
    order = np.argsort(assignment, kind="stable")
    ordered_leaves = assignment[order]
    boundaries = np.flatnonzero(np.diff(ordered_leaves)) + 1
    refined = {}
    for group in np.split(order, boundaries):
        if len(group) >= 32:
            refined[int(assignment[group[0]])] = fit_region(x[group], y[group], depth)
    return refined
