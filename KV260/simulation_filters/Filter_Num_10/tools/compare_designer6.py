"""Compare two sets of lossless RTL captures with the same Designer6 targets."""

import argparse
from pathlib import Path

import numpy as np

from check_pixels import read_rgb, rgb_error


def captures(folder, number):
    stem = f"PIC{number}_filtered"
    for extension in (".bmp", ".png"):
        path = folder / (stem + extension)
        if path.is_file():
            return read_rgb(path)
    raise FileNotFoundError(f"Missing {stem}.bmp or {stem}.png under {folder}")


# Coordinates are for the 2048 x 1152 Designer6 validation images only.
CROPS = {4: [("eyes", 445, 325, 1100, 500), ("beard", 430, 815, 930, 1050)],
         6: [("fleece", 495, 855, 845, 1040)]}


def adjacent_luma_difference(rgb):
    """Mean absolute horizontal/vertical one-pixel BT.601 luma difference."""
    y = rgb @ np.array([0.299, 0.587, 0.114])
    return (np.abs(np.diff(y, axis=0)).mean() + np.abs(np.diff(y, axis=1)).mean()) / 2


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path, help="directory with earlier RTL captures")
    parser.add_argument("candidate", type=Path, help="directory with revised RTL captures")
    parser.add_argument("--targets", type=Path, default=Path(__file__).resolve().parents[1]
                        / "reference" / "Designer6")
    args = parser.parse_args()
    passed = True
    print("Image  RGB MAE (old -> new)  PSNR, dB (old -> new)  Gate")
    for number in (4, 5, 6):
        target = read_rgb(args.targets / f"PIC{number}_Flatten3.png")
        if target.shape != (1152, 2048, 3):
            raise ValueError(f"Designer6 crop gate requires 2048 x 1152 RGB. Got {target.shape}.")
        old, new = captures(args.baseline, number), captures(args.candidate, number)
        old_mae, old_psnr = rgb_error(old, target)
        new_mae, new_psnr = rgb_error(new, target)
        if number == 5:
            accept = new_mae <= old_mae and new_psnr >= old_psnr
        else:
            accept = new_mae < old_mae and new_psnr > old_psnr
        print(f"PIC{number}   {old_mae:7.3f} -> {new_mae:7.3f}    "
              f"{old_psnr:7.3f} -> {new_psnr:7.3f}    {'PASS' if accept else 'FAIL'}")
        passed = passed and accept
        for name, x0, y0, x1, y1 in CROPS.get(number, []):
            box = np.s_[y0:y1, x0:x1]
            before = rgb_error(old[box], target[box])[0]
            after = rgb_error(new[box], target[box])[0]
            accept_crop = after < before
            print(f"  {name} RGB MAE: {before:.4f} -> {after:.4f}  "
                  f"{'PASS' if accept_crop else 'FAIL'}")
            passed = passed and accept_crop
            if name == "fleece":
                before, after = [adjacent_luma_difference(im[box]) for im in (old, new)]
                smooth = after <= before
                print(f"  fleece adjacent luma difference: {before:.4f} -> {after:.4f}  "
                      f"{'PASS' if smooth else 'FAIL'}")
                passed = passed and smooth
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
