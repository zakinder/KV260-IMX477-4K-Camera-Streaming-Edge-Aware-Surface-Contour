"""Render the source-only fixed-point model for a still frame."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

from filter3_base import filter_rgb
from grade import grade
from rev6_smooth import smooth_rgb

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=ROOT / "images/PIC1_decoded_3.bmp")
    parser.add_argument("--output", type=Path, default=ROOT / "results/PIC1_model.png")
    parser.add_argument("--pairs", type=int, choices=[1, 2], default=2)
    args = parser.parse_args()
    with Image.open(args.input) as im:
        source = np.array(im.convert("RGB"))
    result = smooth_rgb(grade(filter_rgb(source)), pairs=args.pairs)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(result).save(args.output)
    print(args.output)


if __name__ == "__main__":
    main()
