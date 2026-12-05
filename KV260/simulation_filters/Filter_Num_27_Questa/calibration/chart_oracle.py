"""Independent numerical model of the complete A.4 color-chart path.

From the filter directory, run
    python calibration/chart_oracle.py ../Filter_Num_1/images/PIC11.jpg reference/PIC11_filtered.jpg
NumPy, Pillow and SciPy are required.
"""
import argparse
import hashlib
from io import BytesIO
import numpy as np
from PIL import Image
from scipy.ndimage import convolve1d

KERNEL = (1, 4, 6, 4, 1)
CHROMA_CAP = np.array([0, 32, 48, 64, 64, 64, 48, 32, 0])
LUMA = np.array([1, 2, 1])


def jpeg100(rgb):
    stream = BytesIO()
    Image.fromarray(rgb.astype(np.uint8)).save(stream, format="JPEG",
                                               quality=100, subsampling=0)
    stream.seek(0)
    with Image.open(stream) as image:
        return np.asarray(image.convert("RGB")).copy()


def natural_balance(source):
    rgb = source.astype(np.int32)
    luma = (rgb @ LUMA + 2) // 4
    horizontal = convolve1d(luma, KERNEL, axis=1, mode="nearest")
    smoothed = (convolve1d(horizontal, KERNEL, axis=0, mode="nearest") + 128) // 256
    guide = np.where(abs(smoothed - luma) <= 2, smoothed, luma)
    target_luma = ((guide + 8) // 17) * 17
    return np.clip(rgb + (target_luma - luma)[..., None], 0, 255)


def smooth_chart(guide):
    rgb = guide.astype(np.int16)
    height, width = rgb.shape[:2]
    padded = np.pad(rgb, ((4, 4), (4, 4), (0, 0)), mode="edge")
    total = np.zeros((height, width, 1), dtype=np.int32)
    sums = np.zeros_like(rgb, dtype=np.int32)
    for row, wy in enumerate(KERNEL):
        for col, wx in enumerate(KERNEL):
            tap = padded[2*row:2*row+height, 2*col:2*col+width]
            keep = np.max(abs(tap-rgb), axis=-1, keepdims=True) <= 24
            weight = (wx * wy) * keep.astype(np.int32)
            total += weight
            sums += tap * weight
    return (sums + total//2) // total


def palette(rgb):
    tone_idx = (rgb @ LUMA + 102) // 136
    tone = 40 + 24*tone_idx
    hi = rgb.max(axis=-1)
    lo = rgb.min(axis=-1)
    span = hi-lo
    chroma = np.minimum(((span+32)//64)*16, CHROMA_CAP[tone_idx])
    pos = 4*(rgb-lo[..., None])
    increasing = np.roll(rgb == hi[..., None], 1, axis=-1)
    level = np.zeros_like(rgb)
    for boundary in (span, 3*span):
        b = boundary[..., None]
        level += (pos > b) | ((pos == b) & increasing)
    hue = level * chroma[..., None] // 2
    return (hue + (tone - (hue @ LUMA)//4)[..., None]).astype(np.uint8)


def clean_labels(rgb, guide):
    h, w = rgb.shape[:2]
    labels = rgb.astype(np.int32) @ [65536, 256, 1]
    padded_rgb = np.pad(guide.astype(np.int16), ((2, 2), (2, 2), (0, 0)), mode="edge")
    padded_labels = np.pad(labels, 2, mode="edge")
    clean = labels.copy()
    for start in range(0, h, 32):
        stop = min(h, start+32)
        center = labels[start:stop]
        source = guide[start:stop].astype(np.int16)
        neighbors = []
        for row in range(5):
            for col in range(5):
                tap = padded_rgb[start+row:stop+row, col:col+w]
                keep = np.max(abs(tap-source), axis=-1) <= 20
                tap_labels = padded_labels[start+row:stop+row, col:col+w]
                neighbors.append(np.where(keep, tap_labels, -1))
        votes = np.stack(neighbors, axis=-1)
        # Count each eligible candidate directly to keep the oracle independent
        # of the streaming RTL's majority-vote reduction.
        best = center.copy()
        best_count = np.zeros_like(center)
        for tap in range(25):
            candidate = votes[..., tap]
            count = np.sum(votes == candidate[..., None], axis=-1)
            choose = (candidate >= 0) & (count > best_count)
            best = np.where(choose, candidate, best)
            best_count = np.where(choose, count, best_count)
        total = np.sum(votes >= 0, axis=-1)
        current = np.sum(votes == center[..., None], axis=-1)
        clean[start:stop] = np.where((2*best_count > total) & (3*current < total),
                                     best, center)
    return np.stack([(clean >> 16) & 255, (clean >> 8) & 255, clean & 255],
                    axis=-1).astype(np.uint8)


def chart(source):
    guide = jpeg100(natural_balance(source))
    return clean_labels(palette(smooth_chart(guide)), guide)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source")
    parser.add_argument("reference")
    args = parser.parse_args()
    with Image.open(args.source) as image:
        source = np.asarray(image.convert("RGB"))
    output = jpeg100(chart(source))
    with Image.open(args.reference) as image:
        expected = np.asarray(image.convert("RGB"))
    if expected.shape != output.shape:
        parser.error(f"RGB image shapes differ: {expected.shape} and {output.shape}")
    mismatches = np.count_nonzero(np.any(output != expected, axis=-1))
    print(f"{mismatches} / {output.shape[0]*output.shape[1]} RGB pixels differ")
    print(hashlib.sha256(output.tobytes()).hexdigest())
    raise SystemExit(int(mismatches != 0))
