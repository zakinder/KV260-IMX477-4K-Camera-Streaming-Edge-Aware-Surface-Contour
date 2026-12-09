"""Refit the streaming color tables from the aligned camera and approved PIC1."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import sparse
from scipy.sparse.linalg import spsolve

if __package__:
    from . import rgb_reference_grade_model as grade
    from .precluster_model import corrected_frame
else:
    import rgb_reference_grade_model as grade
    from precluster_model import corrected_frame

# Locations apply only to the offline fit. Centers and radii are specified
# on the 960x540 annotation. The final column is the regional fit weight.
REGIONS = (
    (472,117,17,43,16), (700,141,43,34,8), (672,477,28,30,8),
    (575,419,49,49,4), (661,275,12,22,4), (520,310,28,30,3),
    (881,224,53,150,3), (120,385,50,30,2), (355,480,38,17,2),
)


def design(corners, shape):
    indices, fractions = corners
    rows = np.arange(len(indices)).repeat(4)
    return sparse.csr_matrix((fractions.ravel()/16, (rows, indices.ravel())),
                             shape=(len(indices), int(np.prod(shape))))


def penalty(shape, smoothing, prior):
    grid = np.arange(np.prod(shape)).reshape(shape)
    edges = np.concatenate([np.stack((np.take(grid, range(n-1), axis).ravel(),
                                      np.take(grid, range(1, n), axis).ravel()), axis=1)
                            for axis, n in enumerate(shape)])
    incidence = sparse.csr_matrix((np.tile([1., -1.], len(edges)),
                                   (np.arange(len(edges)).repeat(2), edges.ravel())),
                                  shape=(len(edges), grid.size))
    return smoothing*(incidence.T @ incidence) + prior*sparse.eye(grid.size)


def robust_fit(matrix, residual, regularizer, importance, scale):
    weights = importance
    for _ in range(4):
        weighted = matrix.multiply(weights[:, None])
        system = (matrix.T @ weighted + regularizer).tocsc()
        table = spsolve(system, weighted.T @ residual)
        error = np.mean(np.abs(matrix @ table - residual), axis=1)
        weights = importance * np.minimum(1., scale/np.maximum(error, 1.))
    return np.rint(table).astype(np.int32)


def fit(camera, target, *, include_region=False):
    height, width = target.shape[:2]
    yy, xx = np.ogrid[:height, :width]
    # Withhold the same complete 64x64 tiles from both steps.
    holdout = (3*(yy//64) + xx//64) % 5 == 0
    draw = np.random.default_rng(260).random((height, width))
    base_weight = np.ones((height, width))
    region_weight = np.ones((height, width))
    for i, (x, y, rx, ry, weight) in enumerate(REGIONS):
        mask = ((xx*960/width-x)/rx)**2 + ((yy*540/height-y)/ry)**2 < 1
        if i < 5:
            base_weight[mask] = 4
        region_weight[mask] = weight

    frame, (local_y, local_rb) = corrected_frame(camera, calibration_inputs=True)
    selected = (~holdout) & (draw < 0.14)
    source = frame[selected].astype(np.int32)
    matrix = design(grade.corners(source), grade.SHAPE)
    initial = robust_fit(matrix, target[selected]-source, penalty(grade.SHAPE,14,6),
                         base_weight[selected],14).clip(-96,96)

    # Fit a bounded change to the original color transfer jointly with the
    # regional correction. The strong prior retains its behavior in colors
    # or neighborhoods with little evidence in the calibration image.
    selected = (~holdout) & (draw < 0.18)
    source = frame[selected].astype(np.int32)
    center = grade.corners(source)
    region = grade.region_corners(source, local_y[selected], local_rb[selected])
    matrix = sparse.hstack([design(center, grade.SHAPE), design(region, grade.REGION_SHAPE)], format="csr")
    baseline = grade.add_residual(source, initial, *center)
    residual = target[selected].astype(np.int32) - baseline
    regularizer = sparse.block_diag([penalty(grade.SHAPE,24,18), penalty(grade.REGION_SHAPE,8,4)], format="csr")
    adjustment = robust_fit(matrix, residual, regularizer, region_weight[selected],10)
    base = np.clip(initial + adjustment[:len(initial)].clip(-12,12), -96,96)
    area = adjustment[len(initial):].clip(-24,24)
    return (base, area) if include_region else base


def write_table(path, table):
    with path.open("w", encoding="ascii", newline="\n") as stream:
        for row in table + 128:
            stream.write(bytes(row.astype(np.uint8)).hex() + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("camera", type=Path)
    parser.add_argument("reference", type=Path)
    parser.add_argument("output", type=Path, help="base transfer ROM")
    parser.add_argument("--regional-output", type=Path, help="also write the matched regional ROM")
    args = parser.parse_args()
    with Image.open(args.camera) as camera, Image.open(args.reference) as target:
        if camera.size != (2048, 1152) or target.size != camera.size:
            parser.error("Use the aligned 2048x1152 PIC1 calibration pair.")
        base, area = fit(np.asarray(camera.convert("RGB")), np.asarray(target.convert("RGB")), include_region=True)
    write_table(args.output, base)
    if args.regional_output:
        write_table(args.regional_output, area)


if __name__ == "__main__":
    main()
