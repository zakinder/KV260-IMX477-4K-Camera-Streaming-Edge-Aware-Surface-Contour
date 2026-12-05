"""Compare the verified PIC1 output with Designer10 and the published baseline."""
import argparse
import csv
import math
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import binary_dilation, gaussian_filter, sobel

ROOT = Path(__file__).resolve().parents[1]
LUMA = np.array([0.2126, 0.7152, 0.0722])


def rgb(path):
    with Image.open(path) as im:
        return np.array(im.convert("RGB"))


def ssim(a, b):
    def local(values):
        return gaussian_filter(values, sigma=1.5, radius=5)[5:-5, 5:-5]

    ma, mb = local(a), local(b)
    ka = (0.01 * 255) ** 2
    kb = (0.03 * 255) ** 2
    va = np.maximum(local(a * a) - ma * ma, 0)
    vb = np.maximum(local(b * b) - mb * mb, 0)
    cov = local(a * b) - ma * mb
    return np.mean((2 * ma * mb + ka) * (2 * cov + kb)
                   / ((ma * ma + mb * mb + ka) * (va + vb + kb)))


def strong_edges(image):
    lum = image.astype(np.float32) @ LUMA.astype(np.float32)
    strength = np.abs(sobel(lum, axis=0)) + np.abs(sobel(lum, axis=1))
    return (strength >= 64)[1:-1, 1:-1]


def edge_f1(measured, reference):
    a, b = strong_edges(measured), strong_edges(reference)
    if not a.any() or not b.any():
        return float(a.any() == b.any())
    yy, xx = np.ogrid[-2:3, -2:3]
    disk = xx * xx + yy * yy <= 4
    precision = (a & binary_dilation(b, structure=disk)).sum() / a.sum()
    recall = (b & binary_dilation(a, structure=disk)).sum() / b.sum()
    return 2 * precision * recall / (precision + recall) if precision + recall else 0


def measure(name, image, target):
    if image.shape != target.shape:
        raise ValueError("All three images must have matching dimensions")
    if min(image.shape[:2]) < 11:
        raise ValueError("SSIM needs a raster at least 11 pixels wide and high")
    difference = image.astype(np.float64) - target
    mse = np.mean(difference ** 2)
    return dict(stage=name, pixels=int(np.prod(image.shape[:2])),
                exact_pixels=int(np.all(image == target, axis=2).sum()),
                rgb_mae=float(np.mean(np.abs(difference))),
                psnr_db=10 * math.log10(255 ** 2 / mse) if mse else math.inf,
                luma_ssim=float(ssim(image @ LUMA, target @ LUMA)),
                edge_f1=float(edge_f1(image, target)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "results/quality.csv")
    args = parser.parse_args()
    base = rgb(ROOT / "reference/PIC1_filter3_baseline.bmp")
    result = rgb(ROOT / "results/PIC1_filtered.bmp")
    target = rgb(ROOT / "reference/Designer10.png")
    rows = [measure("Top-level Filter_Num_3", base, target),
            measure("Integrated RTL", result, target)]
    with args.output.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    for row in rows:
        print("{stage}: MAE {rgb_mae:.5f}, PSNR {psnr_db:.3f}, "
              "SSIM {luma_ssim:.6f}, edge F1 {edge_f1:.6f}, "
              "exact {exact_pixels}/{pixels}".format(**row))


if __name__ == "__main__":
    main()
