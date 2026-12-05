"""Refit the RGB residual ROM from the aligned camera photo and approved PIC1."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import sparse
from scipy.sparse.linalg import spsolve

from precluster_model import corrected_frame
from rgb_reference_grade_model import corners, SHAPE


def fit(camera, target):
    height, width = target.shape[:2]
    yy, xx = np.ogrid[:height, :width]
    # Reserve complete 64x64 tiles for a spatial holdout. Sample the rest
    # reproducibly and give the five marked skin regions more weight.
    holdout = (3*(yy//64) + xx//64) % 5 == 0
    selected = (~holdout) & (np.random.default_rng(260).random((height, width)) < 0.14)
    importance = np.ones((height, width))
    for x, y, rx, ry in ((472,117,17,43), (700,141,43,34), (575,419,49,49),
                         (672,477,28,30), (661,275,12,22)):
        region = ((xx*960/width-x)/rx)**2 + ((yy*540/height-y)/ry)**2 < 1
        importance[region] = 4
    source = corrected_frame(camera, stage6=True)[selected].astype(np.int32)
    residual = target[selected].astype(np.int32) - source
    importance = importance[selected]
    index, fraction = corners(source)
    size = int(np.prod(SHAPE))
    design = sparse.csr_matrix((fraction.ravel()/16, (np.arange(len(source)).repeat(4), index.ravel())),
                               shape=(len(source), size))

    # Penalize differences on adjoining grid nodes and pull unsupported
    # colors toward a zero residual. Reweight outliers in the image pair.
    grid = np.arange(size).reshape(SHAPE)
    edges = np.concatenate([np.stack((np.take(grid, range(n-1), axis).ravel(),
                                      np.take(grid, range(1, n), axis).ravel()), axis=1)
                            for axis, n in enumerate(SHAPE)])
    incidence = sparse.csr_matrix((np.tile([1., -1.], len(edges)),
                                   (np.arange(len(edges)).repeat(2), edges.ravel())),
                                  shape=(len(edges), size))
    penalty = 14*(incidence.T @ incidence) + 6*sparse.eye(size)
    weights = importance
    for _ in range(4):
        weighted = design.multiply(weights[:, None])
        table = spsolve((design.T @ weighted + penalty).tocsc(), weighted.T @ residual)
        error = np.mean(np.abs(design @ table - residual), axis=1)
        weights = importance * np.minimum(1., 14/np.maximum(error, 1.))
    return np.clip(np.rint(table), -96, 96).astype(np.int16)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("camera", type=Path)
    parser.add_argument("reference", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    with Image.open(args.camera) as camera, Image.open(args.reference) as target:
        if camera.size != (2048, 1152) or target.size != camera.size:
            parser.error("Use the aligned 2048x1152 PIC1 calibration pair.")
        table = fit(np.asarray(camera.convert("RGB")), np.asarray(target.convert("RGB")))
    with args.output.open("w", encoding="ascii", newline="\n") as stream:
        for row in table + 128:
            stream.write(bytes(row.astype(np.uint8)).hex() + "\n")


if __name__ == "__main__":
    main()
