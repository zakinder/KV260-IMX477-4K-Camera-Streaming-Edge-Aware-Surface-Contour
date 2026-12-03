"""Compare two sets of lossless RTL captures with the same Designer6 targets."""

import argparse
from pathlib import Path

from check_pixels import read_rgb, rgb_error


def captures(folder, number):
    stem = f"PIC{number}_filtered"
    for extension in (".bmp", ".png"):
        path = folder / (stem + extension)
        if path.is_file():
            return read_rgb(path)
    raise FileNotFoundError(f"Missing {stem}.bmp or {stem}.png under {folder}")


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
        old_mae, old_psnr = rgb_error(captures(args.baseline, number), target)
        new_mae, new_psnr = rgb_error(captures(args.candidate, number), target)
        if number == 5:
            accept = new_mae <= old_mae and new_psnr >= old_psnr
        else:
            accept = new_mae < old_mae and new_psnr > old_psnr
        print(f"PIC{number}   {old_mae:7.3f} -> {new_mae:7.3f}    "
              f"{old_psnr:7.3f} -> {new_psnr:7.3f}    {'PASS' if accept else 'FAIL'}")
        passed = passed and accept
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
