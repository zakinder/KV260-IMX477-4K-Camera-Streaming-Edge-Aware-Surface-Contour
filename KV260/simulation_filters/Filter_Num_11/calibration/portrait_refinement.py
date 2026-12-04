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


def fit_region(x, y, depth, color_sensitive=False):
    if len(y) < 64 or depth == 0 or np.ptp(y, axis=0).max() < 3:
        return representative(y)
    packed = y.astype(np.int32) @ [65536, 256, 1]
    codes, frequency = np.unique(packed, return_counts=True)
    common = codes[np.argsort(-frequency, kind="stable")[:4]]
    # In addition to RGB error, reward splits that separate common flat colors.
    flags = packed[:, None] == common
    if color_sensitive:
        rgb = y.astype(np.int16)
        # Four times the blue-versus-yellow opponent coordinate in RGB8 units.
        blue_opponent = 2 * (2 * rgb[:, 2] - rgb[:, 0] - rgb[:, 1])
        objective = np.column_stack((y, 46 * flags, blue_opponent))
        minimum_leaf = max(8, min(len(y) // 16, 24))
    else:
        objective = np.column_stack((y, 42 * flags))
        minimum_leaf = max(16, min(len(y) // 12, 32))
    tree = DecisionTreeRegressor(max_depth=depth, min_samples_leaf=minimum_leaf, random_state=41)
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


def predict(refinement, x):
    if isinstance(refinement, int):
        return np.full(len(x), refinement, dtype=np.int32)
    feature, boundary, left, right = refinement
    choose_left = x[:, feature] <= boundary
    result = np.empty(len(x), dtype=np.int32)
    result[choose_left] = predict(left, x[choose_left])
    result[~choose_left] = predict(right, x[~choose_left])
    return result


def error_terms(tree, features, target):
    prediction = predict(tree, features)
    delta = ((prediction[:, None] >> [16, 8, 0]) & 255) - target
    blue_error = delta[:, 2] - (delta[:, 0] + delta[:, 1]) / 2
    return np.array([np.maximum(blue_error, 0).mean(), np.abs(blue_error).mean(),
                     np.abs(delta).mean(), np.all(delta == 0, axis=1).mean()])


def choose_region(x, y, depth):
    original = fit_region(x, y, depth)
    if len(y) < 64:
        return original
    candidate = fit_region(x, y, depth, color_sensitive=True)
    if candidate == original:
        return original
    # Decide once per region during fitting. Keep both blue-error measures
    # moving toward the reference and bound the tradeoff in RGB measures.
    excess, chroma_mae, rgb_mae, exact = error_terms(candidate, x, y) - error_terms(original, x, y)
    if excess < -0.01 and chroma_mae < -0.02 and rgb_mae < 0.02 and exact >= -0.002:
        return candidate
    return original


# Integer RGB adjustments are learned offline using the same source features and
# reference pixels as the original leaf fit. No extra hardware stage is needed.
def blue_balance(color, rgb):
    if len(rgb) < 32:
        return color
    old = (color >> np.array([16, 8, 0])) & 255
    offsets = [(r, g, b) for r in (0, 1, 2, 4)
               for g, b in ((0, 0), (0, -1), (0, -2), (0, -3), (0, -4),
                            (-1, -2), (1, -3), (2, -6), (0, -6), (0, -8))]
    warm = np.unique(offsets, axis=0)
    choices = np.clip(old + np.vstack(([0, 0, 0], warm, -warm)), 0, 255)
    reference = rgb.astype(np.int64)
    def components(values):
        return np.column_stack((values, 2*values[:, 2] - values[:, 1] - values[:, 0]))
    values, candidates = components(reference), components(choices)
    signed = (candidates[:, 3] - np.mean(values[:, 3])) / 2
    if abs(signed[0]) < 2:
        return color
    costs = []
    for v, c in zip(values.T, candidates.T):
        levels, counts = np.unique(v, return_counts=True)
        j = np.searchsorted(levels, c, side="right")
        mass = np.r_[0, counts.cumsum()]
        moments = np.r_[0, (counts * levels).cumsum()]
        costs.append((2*(mass[j]*c - moments[j]) + moments[-1] - len(v)*c) / len(v))
    mae = np.mean(costs[:3], axis=0)
    chroma = costs[3] / 2
    codes = choices @ [65536, 256, 1]
    observed, counts = np.unique(reference @ [65536, 256, 1], return_counts=True)
    j = np.searchsorted(observed, codes).clip(0, len(counts) - 1)
    exact = np.where(codes == observed[j], counts[j], 0) / len(rgb)
    loss = (mae-mae[0]) + 0.6*(chroma-chroma[0]) - 5*(exact-exact[0])
    loss[(abs(signed) > .99*abs(signed[0])) | (mae > mae[0]) | (exact < exact[0]-.04)] = 0
    best = np.argmin(loss)
    if loss[best] >= -.04:
        return color
    delta = choices[best] - old
    # Reduce cooling moves while preserving the full over-blue correction.
    if 2*delta[2] > delta[0] + delta[1]:
        delta = np.sign(delta) * ((2 * abs(delta) + 1) // 4)
    return int((old + delta) @ [65536, 256, 1])


def balance_region(node, x, rgb):
    if not isinstance(node, tuple):
        return blue_balance(node, rgb)
    feature, threshold, low, high = node
    left = x[:, feature] <= threshold
    low = balance_region(low, x[left], rgb[left])
    high = balance_region(high, x[~left], rgb[~left])
    return low if low == high else (feature, threshold, low, high)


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
            samples, colors = x[group], y[group]
            region = choose_region(samples, colors, depth)
            refined[int(assignment[group[0]])] = balance_region(region, samples, colors)
    return refined
