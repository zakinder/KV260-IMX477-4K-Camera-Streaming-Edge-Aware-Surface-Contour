"""Check the camera profile on fixed crops of the supplied PIC1, at 960x540."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image


DEFAULT = Path(__file__).resolve().parents[1] / "results/960x540/PIC1_image_balance.bmp"

# (left, top, right, bottom), desired order, minimum coverage. These ROIs
# are fixture-specific acceptance criteria. The RTL does not use coordinates.
CROPS = (
    ("Behind chair", (24, 18, 264, 163), "GRB", 0.70),
    ("Wall", (810, 52, 948, 363), "GRB", 0.95),
    ("Jacket", (253, 459, 435, 526), "GRB", 0.95),
    ("Chair", (43, 355, 178, 450), "GRB", 0.95),
    ("Cheek", (465, 244, 540, 348), "RGB", 0.99),
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bmp", type=Path, nargs="?", default=DEFAULT)
    args = parser.parse_args()
    with Image.open(args.bmp) as image:
        if image.size != (960, 540):
            parser.error("Use the supplied PIC1 balance output at 960x540.")
        pixels = np.array(image.convert("RGB"))
    passed = True
    for name, (x0, y0, x1, y1), order, minimum in CROPS:
        r, g, b = pixels[y0:y1, x0:x1].transpose(2, 0, 1)
        red = np.mean((r > g) & (g > b))
        green = np.mean((g > r) & (r > b))
        ok = red >= minimum if order == "RGB" else green >= minimum and red <= 0.01
        print(f"{name:14} R>G>B {red:6.2%}  G>R>B {green:6.2%}  {'PASS' if ok else 'FAIL'}")
        passed &= ok
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
