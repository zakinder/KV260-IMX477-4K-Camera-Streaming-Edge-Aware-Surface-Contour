"""Fit one 30-word RGB palette to each PIC1..PIC12 input photograph."""
import argparse
from collections import Counter
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

if __package__:
    from .precluster_model import camera_gain_capture, corrected_frame
else:
    from precluster_model import camera_gain_capture, corrected_frame


PROJECT = Path(__file__).resolve().parents[1]
LANES = 30


def training_colors(path):
    # Area sampling and a median filter limit the influence of sensor noise and
    # JPEG ringing on palette fitting. The testbench still streams the source.
    with Image.open(path) as source:
        corrected = corrected_frame(np.asarray(source.convert("RGB")),
                                    preserve_camera_gain=camera_gain_capture(Path(path).stem))
        sample = Image.fromarray(corrected)
    sample.thumbnail((480, 480), Image.Resampling.BOX, reducing_gap=None)
    sample = sample.filter(ImageFilter.MedianFilter(3))
    bins = {}
    for count, (r, g, b) in sample.getcolors(sample.width * sample.height):
        key = (r >> 3, g >> 3, b >> 3)
        totals = bins.setdefault(key, [0, 0, 0, 0])
        totals[0] += count * r
        totals[1] += count * g
        totals[2] += count * b
        totals[3] += count

    points, weights = [], []
    for _, (r, g, b, n) in sorted(bins.items()):
        points.append(((r + n // 2) // n, (g + n // 2) // n, (b + n // 2) // n))
        # A large wall should not consume all the centroids at the expense of
        # small, coherent colors in eyes, hair, clothing and saturated objects.
        weights.append(max(1, round(n ** 0.8)))
    return points, weights


def distance(a, b):
    return (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2


def fit_centers(points, weights):
    # Deterministic seeding progressively covers the most costly unserved bin.
    index = max(range(len(points)), key=weights.__getitem__)
    nearest = [3 * 255 ** 2 + 1] * len(points)
    centers = []
    for _ in range(min(LANES, len(points))):
        center = points[index]
        centers.append(center)
        nearest = [min(old, distance(p, center)) for old, p in zip(nearest, points)]
        index = max(range(len(points)), key=lambda i: nearest[i] * weights[i])

    # Weighted Lloyd iterations use RGB distance to match the hardware lanes.
    for _ in range(16):
        totals = [[0, 0, 0, 0] for _ in centers]
        for p, w in zip(points, weights):
            best = min(range(len(centers)), key=lambda i: distance(p, centers[i]))
            acc = totals[best]
            for channel in range(3):
                acc[channel] += w * p[channel]
            acc[3] += w
        updated = [
            tuple((v + acc[3] // 2) // acc[3] for v in acc[:3]) if acc[3] else old
            for acc, old in zip(totals, centers)
        ]
        if updated == centers:
            break
        centers = updated
    return centers


def luma(rgb):
    return (77 * rgb[0] + 150 * rgb[1] + 29 * rgb[2] + 128) >> 8


def cartoon_color(rgb, step=16):
    y = luma(rgb)
    band = min(255, step * ((y + step // 2) // step))
    if max(rgb) - min(rgb) <= 6:
        return (band, band, band)
    # Retain hue while softening chroma. Adjacent colors share matte luma bands.
    return tuple(max(0, min(255, band + round((c - y) * 0.94))) for c in rgb)


def make_palette(path):
    points, weights = training_colors(path)
    # Compress the true scene histogram through the same grade used on cluster
    # centers. Support and spacing must be measured *after* matte tone banding.
    support = Counter()
    for point, weight in zip(points, weights):
        support[cartoon_color(point)] += weight

    palette = []
    total = sum(weights)
    neutral = sorted((c, w) for c, w in support.items() if c[0] == c[1] == c[2])
    for tail in ([(c, w) for c, w in neutral if c[0] <= 64],
                 [(c, w) for c, w in reversed(neutral) if c[0] >= 192]):
        mass = 0
        for color, weight in tail:
            mass += weight
            if mass >= total * 0.0015:
                palette.append(color)
                break

    # Keep the most representative fitted swatch when several Lloyd centers
    # collapse into one small RGB neighborhood. Lane ordering is resolved last.
    centers = sorted(set(map(cartoon_color, fit_centers(points, weights))))
    coverage = Counter()
    for color, weight in support.items():
        winner = min(centers, key=lambda c: distance(color, c))
        coverage[winner] += weight
    while centers and len(palette) < LANES:
        gaps = {c: min((distance(c, k) for k in palette), default=3 * 255**2)
                for c in centers}
        eligible = [c for c in centers if gaps[c] >= 12**2]
        if not eligible:
            break
        best = max(eligible, key=lambda c: coverage[c] * gaps[c])
        palette.append(best)
        centers.remove(best)

    # Spend free lanes on populated colors with large residual error. In scenes
    # with a narrow gamut, allow a supported half-step *only* when the coarse
    # bands cannot fill all lanes with visually distinct colors.
    evidence = max(1, round(total * 0.00015))
    halfway = Counter()
    for point, weight in zip(points, weights):
        if 6 <= luma(point) % 16 <= 10:
            halfway[cartoon_color(point, step=8)] += weight

    for histogram, spacing in ((support, 12), (support, 9), (halfway, 12),
                               (halfway, 9), (support, 6), (support, 3)):
        if len(palette) == LANES:
            break
        errors = {c: min(distance(c, k) for k in palette)
                  for c, w in sorted(histogram.items()) if w >= evidence}
        while len(palette) < LANES:
            eligible = (c for c, e in errors.items() if e >= spacing**2)
            best = max(eligible, key=lambda c: errors[c] * histogram[c], default=None)
            if best is None:
                break
            palette.append(best)
            for c in errors:
                errors[c] = min(errors[c], distance(c, best))
    ordered = sorted(palette, key=lambda c: (luma(c), c))
    return ordered + [ordered[-1]] * (LANES - len(ordered))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--images", type=Path, default=PROJECT / "images")
    parser.add_argument("--output", type=Path, default=PROJECT / "palettes")
    args = parser.parse_args()
    paths = {p.name.lower(): p for p in args.images.iterdir()}
    args.output.mkdir(parents=True, exist_ok=True)
    for number in range(1, 13):
        stem = f"PIC{number}"
        source = paths.get(stem.lower() + ".jpg")
        if source is None:
            parser.error(f"Missing {stem}.jpg in {args.images}")
        palette = make_palette(source)
        target = args.output / (stem + ".hex")
        target.write_bytes("".join(bytes(c).hex().upper() + "\n" for c in palette).encode("ascii"))
        print(f"{source.name} -> {target.name}: {len(set(palette))} colors", flush=True)


if __name__ == "__main__":
    main()
