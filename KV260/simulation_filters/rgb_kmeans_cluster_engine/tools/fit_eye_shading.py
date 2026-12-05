"""Create a copy of a surface-detail profile with calibrated sclera and lower-lid shading."""
import argparse
import shutil
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image
from sklearn.tree import DecisionTreeRegressor

from simulate import calibrated_eye_geometry
from tools import surface_detail as detail
from tools.matte_model import _apply_apertures, _cross_pass


def fit_pages(source, balanced, reference, profile, output):
    with Image.open(balanced) as image:
        size = image.size
        rgb = np.asarray(image.convert("RGB"))
    with Image.open(reference) as image:
        target = np.asarray(image.convert("RGB").resize(size, Image.Resampling.LANCZOS), dtype=np.int32)
    _, curves, _, warm = calibrated_eye_geometry(source, size, profile)
    if not curves:
        raise ValueError(f"No calibrated scleral contours for {source.name}")
    colors = np.asarray([list(bytes.fromhex(line)) for line in
                         (profile / "matte_palette.hex").read_text().split()], dtype=np.int32)
    if colors.shape != (30, 3):
        raise ValueError("Expected 30 RGB888 palette entries")

    spatial = _cross_pass(_cross_pass(rgb))
    band = detail.eye_shading_band(spatial.shape[:2], curves)
    selected = band != 0
    # The preconditioner supplies its own neutral core. Give the rim and the
    # lower-lid transition greater weight when fitting their surface colors.
    tiers = _apply_apertures(spatial, spatial.copy(), colors, curves, warm, return_tiers=True)
    weights = (1.0 + (band == 2) + ((tiers >= 0) & (tiers < 2)))[selected]
    features = detail.detail_features(spatial, strands=True, eye_band=band)[selected]
    target = target[selected]
    warmth = target[:, 0] - target[:, 2]
    estimator = DecisionTreeRegressor(max_depth=detail.DEPTH-detail.EYE_LEVEL,
                                      min_samples_leaf=2, random_state=4)
    estimator.fit(features, np.column_stack((target, .65*warmth)), sample_weight=weights)
    tree = estimator.tree_
    leaves = estimator.apply(features)
    costs = []
    for color in colors:
        error = np.abs(target-color).sum(axis=1) + .45*np.abs(warmth-(color[0]-color[2]))
        costs.append(np.bincount(leaves, weights*error, minlength=tree.node_count))
    pages = dict(detail.decision_roms(tree, np.stack(costs, axis=1), detail.EYE_LEVEL, detail.eye_capacity))

    # Keep the complete base tree when replacing or adding an eye page.
    updates = []
    for level in range(detail.DEPTH+1):
        path = profile / detail.rom_name(level)
        bank = np.loadtxt(path, dtype=np.int32, ndmin=1, converters=lambda word: int(word, 16))
        if level == 0:
            had_pages = bool(int(bank[0]) & detail.EYE_ENTRY)
        n = detail.capacity(level)
        if len(bank) != n + (detail.eye_capacity(level) if had_pages else 0):
            raise ValueError(f"Invalid bank length in {path}")
        if level == 0:
            bank[0] |= detail.EYE_ENTRY
        elif level in pages:
            bank = np.concatenate((bank[:n], pages[level]))
        else:
            continue
        updates.append((path.name, bank, "%02X" if level == detail.DEPTH else "%07X"))

    output = output.resolve()
    if output.exists() or profile.resolve() in output.parents:
        raise ValueError("The output must be a new directory outside the input profile")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as work:
        staged = Path(work) / "profile"
        shutil.copytree(profile, staged)
        for name, bank, fmt in updates:
            np.savetxt(staged / name, bank, fmt=fmt)
        staged.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("input", "balanced", "reference", "profile", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    fit_pages(args.input, args.balanced, args.reference, args.profile, args.output)
