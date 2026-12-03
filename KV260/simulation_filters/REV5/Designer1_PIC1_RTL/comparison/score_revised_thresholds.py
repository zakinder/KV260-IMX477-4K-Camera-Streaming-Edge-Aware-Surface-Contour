"""Score and independently check captured full-frame T_R trials in the revised project.

From the project root, run run.cmd and run.cmd region N for the selected N.
Run this script with --project . --output revised_threshold_sweep.csv.
Requires the project's sim modules, NumPy, SciPy and Pillow.
"""
import argparse
import csv
import hashlib
from pathlib import Path
import sys

import numpy as np
from PIL import Image


def rgb(path):
    with Image.open(path) as im:
        return np.array(im.convert("RGB"))


def rtl_hash(rtl):
    digest = hashlib.sha256()
    for text in (rtl / "files.f").read_text(encoding="utf-8").splitlines():
        name = text.partition("#")[0].strip()
        if name:
            digest.update(name.encode() + b"\x00" + (rtl/name).read_text(encoding="utf-8").encode() + b"\x00")
    return digest.hexdigest()


def model_stripes(source, threshold):
    from check_model import expected
    # Horizontal stripes keep simulation-model memory bounded. The overlap
    # covers the complete vertical support of the chained stencil operations.
    height = source.shape[0]
    for y in range(0, height, 256):
        end = min(height, y+256)
        lo, hi = max(0, y-144), min(height, end+144)
        words = expected(source[lo:hi], region_track_threshold=threshold)[y-lo:end-lo]
        channels = np.stack([(words >> shift) & 255 for shift in (22,12,2)], axis=-1).astype(np.uint8)
        yield y, end, channels


def verify_model(source, captured, threshold):
    height,width = source.shape[:2]
    errors = 0
    for y,end,channels in model_stripes(source, threshold):
        errors += int(np.any(channels != captured[y:end], axis=2).sum())
    if errors:
        raise ValueError(f"T_R={threshold}: {errors} model disagreements in {width*height} RGB pixels")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("--captures", type=Path, help="Capture directory (default: PROJECT/results)")
    parser.add_argument("--thresholds", type=int, nargs="+", default=[5,6,8,9], choices=range(5,18))
    parser.add_argument("--output", type=Path, default=Path("revised_threshold_sweep.csv"))
    args = parser.parse_args()
    project = args.project.resolve()
    sys.path.insert(0, str(project / "sim"))
    from compare_structure import analyze, REGIONS, CROP_H, CROP_W
    from surface_metrics import anatomical_features, anatomical_scores, eye_bridge_levels, eye_bridge_scores, flat_components
    result_dir = args.captures or project / "results"
    source = rgb(project / "images" / "PIC1.JPG")
    reference = rgb(project / "reference" / "Designer1_PIC1_2048x1152.jpg")
    previous = rgb(project / "comparison" / "PIC1_previous.bmp")
    reference_anatomy = anatomical_features(reference)
    reference_bridge = eye_bridge_levels(reference)
    fields = ("eye_median_column_gap", "right_eye_median_column_gap", "eye_column_gap_mae",
              "right_eye_column_gap_mae", "eye_bridge_luma_mae", "right_eye_bridge_luma_mae",
              "crown_highlight_coverage_pct", "crown_highlight_shape_f1", "hair_highlight_shape_f1")
    common = dict(rtl_sha256=rtl_hash(project / "rtl"), T0=4, TC=18)
    with args.output.open("w", newline="", encoding="utf-8") as stream:
        writer = None
        for t in args.thresholds:
            stem = f"PIC1_region{t}_filtered"
            if t == 6 and not (result_dir / (stem + ".bmp")).is_file():
                stem = "PIC1_filtered"
            path = result_dir / (stem + ".bmp")
            image = rgb(path)
            if image.shape != (1152,2048,3) or image.shape != reference.shape or image.shape != source.shape:
                raise ValueError(f"Wrong dimensions in {path}")
            log = (result_dir / (stem + "_simulation.log")).read_text(encoding="utf-8", errors="replace")
            if "AXI PASS: input=2359296 output=2359296" not in log or f"region threshold={t}" not in log:
                raise ValueError(f"Missing testbench transfer or threshold evidence in {stem} log")
            differences = np.abs(image.astype(np.int16) - reference)
            anatomy = anatomical_scores(anatomical_features(image),reference_anatomy)
            anatomy.update(eye_bridge_scores(eye_bridge_levels(image), reference_bridge))
            features = analyze(image)
            row = dict(TR=t, **common, width=2048, height=1152, transfers=2359296,
                       exact=int(np.all(differences == 0, axis=2).sum()), mae=float(differences.mean()),
                       short=int(features["fragments"].sum()), dark=int(features["dark_point"].sum()),
                       changed_rgb_vs_previous=int(np.any(image != previous, axis=2).sum()))
            row.update({key:anatomy[key] for key in fields})
            for region in ("Cheek","Forehead","Jacket collar"):
                x,y = REGIONS[region]
                for key,value in flat_components(features["flat"][y:y+CROP_H,x:x+CROP_W]).items():
                    row[region + " " + key] = value
            del features
            row["bmp_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
            row["model_mismatches_rgb_pixels"] = verify_model(source, image, t)
            if writer is None:
                writer = csv.DictWriter(stream, fieldnames=row)
                writer.writeheader()
            writer.writerow(row)
            stream.flush()
            print(f"T_R={t}: {row['exact']} exact RGB pixels; RGB MAE {row['mae']:.5f}; independent model passed", flush=True)


if __name__ == "__main__":
    main()
