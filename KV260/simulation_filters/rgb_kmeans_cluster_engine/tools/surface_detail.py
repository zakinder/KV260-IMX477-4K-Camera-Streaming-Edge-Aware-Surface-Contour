"""Packed 20-level selector for fine surface transitions."""
from pathlib import Path

import numpy as np

try:
    from .surface_bands import features
except ImportError:
    from surface_bands import features

DEPTH = 20
ADDRESS_BITS = 12
LEAF = 1 << 26
# The root always uses child pair zero. Its unused pointer field can name an
# optional local tree for pixels in a calibrated eye neighborhood.
WIDE_LID = 1 << 24
EYE_ENTRY = 1 << 25
EYE_LEVEL = 8
EYE_ADDRESS_BITS = 8


def rom_name(level):
    return f"surface_detail_{level:02d}.hex"


def capacity(level):
    return 1 << min(level, ADDRESS_BITS)


def eye_capacity(level):
    return 0 if level < EYE_LEVEL else 1 << min(level - EYE_LEVEL, EYE_ADDRESS_BITS)


def strand_features(spatial, base):
    luma = (spatial.astype(np.int32) @ [77, 150, 29]) >> 8
    # Replicate borders. Each slice uses only earlier columns and lines.
    h, w = luma.shape
    padded = np.pad(luma, ((5, 0), (4, 0)), mode="edge")

    def tap(lines, columns):
        return padded[5-lines:5-lines+h, 4-columns:4-columns+w]

    center = tap(3, 2)
    near = tap(3, 1)
    ridges = [center - np.maximum(tap(3-dy, 2-dx), tap(3+dy, 2+dx))
              for dx, dy in ((2, 0), (0, 2), (2, 2), (2, -2))]
    return np.dstack((near, tap(2, 0), tap(4, 0), center, base[..., 3]-near,
                      *ridges, np.maximum.reduce(ridges),
                      near-base[..., 6], near-base[..., 9]))


def detail_features(spatial, strands=False, eye_band=None):
    base = features(spatial)
    original = np.dstack((base,
                          base[..., :3] - base[..., 9:12],
                          base[..., :3] - base[..., 18:21],
                          base[..., 9:12] - base[..., 18:21],
                          base[..., 1] - base[..., 2],
                          base[..., 3] - base[..., 15]))
    if not strands:
        return original
    guides = strand_features(spatial, base)
    return np.dstack((original, guides)) if eye_band is None else np.dstack((original, guides, eye_band))


def eye_shading_geometry(shape, apertures, wide_lid=False):
    """Return the winning band and its signed offsets from the middle-left and bottom landmarks."""
    y, x = np.ogrid[:shape[0], :shape[1]]
    band = np.zeros(shape, dtype=np.uint8)
    offsets = np.zeros((*shape, 2), dtype=np.int16)
    for y0, y1, *knots, _cap in apertures:
        h = y1 - y0
        if h <= 0 or any(l > r for l, r in zip(knots[::2], knots[1::2])):
            continue
        lower = y >= y1 - (h >> 2)
        margin = np.where(lower, h if wide_lid else (3 * h) >> 2, h >> 3)
        reach = (3*h) >> 2 if wide_lid else h >> 1
        near = ((y >= y0 - (h >> 2)) & (y <= y1 + reach)
                & (x >= min(knots[2], knots[4]) - margin)
                & (x <= max(knots[3], knots[5]) + margin))
        candidate = 1 + lower.astype(np.uint8)
        take = near & (candidate > band)
        np.copyto(offsets[..., 0], np.clip(x-min(knots[2], knots[4]), -512, 511), where=take, casting="unsafe")
        np.copyto(offsets[..., 1], np.clip(y-y1, -512, 511), where=take, casting="unsafe")
        np.copyto(band, candidate, where=take)
    return band, offsets


def eye_shading_band(shape, apertures):
    return eye_shading_geometry(shape, apertures)[0]


def classify_with_eye_mask(spatial, directory, eye_apertures=()):
    root_word = int((Path(directory) / rom_name(0)).read_text().strip(), 16)
    band, offsets = eye_shading_geometry(spatial.shape[:2], eye_apertures, bool(root_word & WIDE_LID))
    geometry = np.dstack((band, offsets)) if root_word & WIDE_LID else band
    inputs = detail_features(spatial, strands=True, eye_band=geometry)
    eye_pages = False
    in_eye = band != 0
    address = np.zeros(spatial.shape[:2], dtype=np.int32)
    slot = np.zeros_like(address)
    for level in range(DEPTH + 1):
        table = np.loadtxt(Path(directory) / rom_name(level), dtype=np.int32,
                           converters=lambda word: int(word, 16), ndmin=1)
        if level == 0 and len(table) == 1:
            eye_pages = bool(int(table[0]) & EYE_ENTRY)
        page = eye_capacity(level) if eye_pages else 0
        if len(table) != capacity(level) + page:
            raise ValueError(f"Invalid detail ROM length at level {level}")
        if page:
            address = np.where(in_eye, capacity(level) + (address & (page - 1)), address)
            if level == EYE_LEVEL:
                slot = np.where(in_eye, 0, slot)
        word = table[address]
        if level == DEPTH:
            slot = np.where(slot == 0, word, slot)
            if np.any((slot < 1) | (slot > 30)):
                raise ValueError("Invalid detail palette slot")
            return slot, in_eye if eye_pages else np.zeros_like(in_eye)
        terminal = (word & LEAF) != 0
        slot = np.where((slot == 0) & terminal, word & 31, slot)
        feature = ((word >> 10) & 31) | ((word >> 27) << 5)
        if np.any(feature >= inputs.shape[-1]):
            raise ValueError(f"Invalid detail feature at level {level}")
        value = np.take_along_axis(inputs, feature[..., None], axis=2)[..., 0]
        pair = 0 if level == 0 else (word >> 15) & 2047
        address = np.where(slot != 0, 0, 2 * pair + (value > (word & 1023)-512))


def classify(spatial, directory, eye_apertures=()):
    return classify_with_eye_mask(spatial, directory, eye_apertures)[0]


def decision_roms(tree, costs, first_level, bank_size):
    """Pack a fitted subtree into the available child pairs at each level."""
    for node in reversed(range(tree.node_count)):
        left, right = tree.children_left[node], tree.children_right[node]
        if left >= 0:
            costs[node] = costs[left] + costs[right]
    slots = costs.argmin(axis=1) + 1

    nodes = np.array([0], dtype=int)
    for level in range(first_level, DEPTH + 1):
        if level == DEPTH:
            words = np.ones(bank_size(level), dtype=int)
            words[:len(nodes)] = slots[nodes]
            yield level, words
            break
        words = np.full(bank_size(level), LEAF | 1, dtype=int)
        words[:len(nodes)] = LEAF | slots[nodes]
        branches = np.flatnonzero(tree.children_left[nodes] >= 0)
        limit = bank_size(level + 1) // 2
        if len(branches) > limit:
            parents = nodes[branches]
            # Keep the splits that reduce the palette reconstruction error most.
            left, right = tree.children_left[parents], tree.children_right[parents]
            gain = costs[parents].min(1) - costs[left].min(1) - costs[right].min(1)
            branches = np.sort(branches[np.argsort(-gain, kind="stable")[:limit]])
        parents = nodes[branches]
        threshold = np.floor(tree.threshold[parents]).astype(int) + 512
        feature = tree.feature[parents]
        words[branches] = ((feature >> 5) << 27) | (np.arange(len(parents)) << 15) | ((feature & 31) << 10) | threshold
        yield level, words
        nodes = np.column_stack((tree.children_left[parents], tree.children_right[parents])).ravel()


def patched_eye_banks(profile, pages, wide_lid=False):
    """Yield the root and detail banks with their calibrated eye pages installed."""
    # Keep the complete base tree when replacing or adding an eye page.
    for level in range(DEPTH+1):
        path = profile / rom_name(level)
        bank = np.loadtxt(path, dtype=np.int32, ndmin=1, converters=lambda word: int(word, 16))
        if level == 0:
            had_pages = bool(int(bank[0]) & EYE_ENTRY)
        n = capacity(level)
        if len(bank) != n + (eye_capacity(level) if had_pages else 0):
            raise ValueError(f"Invalid bank length in {path}")
        if level == 0:
            bank[0] = (int(bank[0]) & ~WIDE_LID) | EYE_ENTRY | (WIDE_LID if wide_lid else 0)
        elif level in pages:
            bank = np.concatenate((bank[:n], pages[level]))
        else:
            continue
        yield path.name, bank, "%02X" if level == DEPTH else "%07X"
