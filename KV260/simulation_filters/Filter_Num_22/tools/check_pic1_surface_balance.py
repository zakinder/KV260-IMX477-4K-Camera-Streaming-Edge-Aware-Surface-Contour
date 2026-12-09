"""Compare the captured PIC1 balance against the approved BMP at any testbench size."""
import argparse
import hashlib
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DEFAULT = ROOT / "results/960x540/PIC1_image_balance.bmp"
REFERENCE = ROOT / "reference/PIC1_reference_balanced_2048x1152.bmp"
# Center X/Y, radii in the original 960x540 annotation, allowed mean RGB error.
REGIONS = (
    ("Temple", 472,117,17,43, 9.8), ("Forehead", 700,141,43,34, 5.6),
    ("Chin", 672,477,28,30, 5.7), ("Mouth shadow", 575,419,49,49, 6.0),
    ("Nose highlight", 661,275,12,22, 4.2), ("Cheek", 520,310,28,30, 6.5),
    ("Wall", 881,224,53,150, 1.7), ("Chair", 120,385,50,30, 3.3),
    ("Jacket", 355,480,38,17, 6.8), ("Behind chair", 120,100,72,42, 3.6),
)
# SHA-256 over top-down RGB888, measured in the parent RTL before calibration.
PIC10_BASELINE = {
    (960, 540): "6cb214cca30538f7337b3a0e91a88ff60b8a09c6c8ad790fdf69ab1510c041e5",
    (1920, 1080): "497084b6fbb3fc512f3ed00b1d0623aa9ed5b39bff15ae4ad84c420445dd0c96",
    (2048, 1152): "57c8362678215a95858c7fe2fd5578e1f9adfa5beb5c39eb6d721896cf32d47a",
}


def check_pic1(capture, reference):
    with Image.open(capture) as image, Image.open(reference) as target:
        size = image.size
        if size not in PIC10_BASELINE or target.size != (2048, 1152):
            raise ValueError("Use a supported output size and the full-size PIC1 reference.")
        actual = np.asarray(image.convert("RGB"), dtype=np.int16)
        target = target.convert("RGB").resize(size, Image.Resampling.LANCZOS)
        expected = np.asarray(target, dtype=np.int16)
    w, h = size
    yy, xx = np.ogrid[:h, :w]
    error = np.mean(np.abs(actual - expected), axis=2)
    holdout = (3*(yy*1152//h//64) + xx*2048//w//64) % 5 == 0
    passed = error.mean() <= 5.6 and error[holdout].mean() <= 5.9
    print(f"PIC1 {w}x{h}: mean RGB error {error.mean():.2f}, holdout {error[holdout].mean():.2f}")
    for name, x, y, rx, ry, limit in REGIONS:
        mask = ((xx*960/w-x)/rx)**2 + ((yy*540/h-y)/ry)**2 < 1
        mae = error[mask].mean()
        ok = mae <= limit
        message = f"{name:16s} RGB error {mae:5.2f}  limit {limit:3.1f}"
        if name in ("Chin", "Forehead"):
            gray = (np.ptp(actual[mask], axis=1) <= 6).mean()
            goal = (np.ptp(expected[mask], axis=1) <= 6).mean()
            ok &= abs(gray-goal) <= 0.05
            message += f"  near-gray {gray:.1%}  target {goal:.1%}"
        if name == "Chin":
            weights = np.array([77, 150, 29], dtype=np.int32)
            y = np.median(actual[mask] @ weights) / 256
            target_y = np.median(expected[mask] @ weights) / 256
            ok &= abs(y-target_y) <= 3.5
            message += f"  median luma {y:.1f}  target {target_y:.1f}"
        print(message, "PASS" if ok else "FAIL")
        passed &= ok
    return size, passed


def check_series(folder, size):
    passed = True
    # Fixed fixtures without corresponding approved images. These limits
    # catch the previous blown highlights and are specific to these photos.
    limits = {2: 0.005, 3: 0.005, 4: 0.0025, 5: 0.0025, 6: 0.02, 7: 0.005}
    for i in (*limits, 10):
        with Image.open(folder / f"PIC{i}_image_balance.bmp") as image:
            if image.size != size:
                raise ValueError(f"PIC{i} size differs from PIC1")
            rgb = image.convert("RGB")
            if i == 10:
                ok = hashlib.sha256(rgb.tobytes()).hexdigest() == PIC10_BASELINE[size]
                message = "PIC10 previous RTL pixel hash"
            else:
                near_clip = (np.asarray(rgb).max(axis=2) >= 250).mean()
                ok = near_clip <= limits[i]
                message = f"PIC{i} near-clipped pixels {near_clip:.2%}  limit {limits[i]:.2%}"
        print(message, "PASS" if ok else "FAIL")
        passed &= ok
    return passed


def check_camera_gains(results, inputs):
    # The upper-right wall patch is common to the two 960x540 camera fixtures.
    passed = True
    for number in (4, 5):
        stem = f"PIC{number}"
        source = next((p for p in inputs.iterdir()
                       if p.stem.upper() == stem and p.suffix.lower() in (".jpg", ".jpeg")), None)
        if source is None:
            raise FileNotFoundError(f"{stem} JPEG missing in {inputs}")
        with Image.open(source) as photo, Image.open(results / f"{stem}_image_balance.bmp") as bmp:
            if bmp.size != (960, 540):
                raise ValueError("Camera-gain acceptance limits apply to the 960x540 captures.")
            reference = photo.convert("RGB").resize(bmp.size, Image.Resampling.LANCZOS)
            camera = np.asarray(reference, dtype=np.int16)
            output = np.asarray(bmp.convert("RGB"), dtype=np.int16)
        error = np.abs(np.diff(output, axis=2) - np.diff(camera, axis=2))
        whole = error.mean()
        wall = error[30:115, 690:900].mean()
        ok = whole <= 2 and wall <= 2
        print(f"{stem} mean channel-difference error {whole:.2f}, wall {wall:.2f}, limit 2.00",
              "PASS" if ok else "FAIL")
        passed &= ok
    return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bmp", type=Path, nargs="?", default=DEFAULT)
    parser.add_argument("--reference", type=Path, default=REFERENCE)
    parser.add_argument("--series", action="store_true", help="also check PIC2-PIC7 highlights and PIC10 pixels")
    parser.add_argument("--camera-images", type=Path, metavar="DIR",
                        help="also compare PIC4/PIC5 color against camera JPEGs at 960x540")
    args = parser.parse_args()
    size, passed = check_pic1(args.bmp, args.reference)
    if args.series:
        passed &= check_series(args.bmp.parent, size)
    if args.camera_images:
        passed &= check_camera_gains(args.bmp.parent, args.camera_images)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
