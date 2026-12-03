"""Verify actual Flatten3 AXI sink pixels and optionally score a Designer6 target.

Usage: python tools/check_pixels.py decoded.bmp filtered.bmp [--jpeg PIC4.jpg]
           [--reference reference/Designer6/PIC4_Flatten3.png]

The mathematical oracle reads the source raster and never writes the RTL output.
NumPy and Pillow are required.
"""

import argparse
from math import log10

import numpy as np
from PIL import Image


# Filter_Num_1's raster model for the two reused edge-aware surface passes.
def luma(rgb):
    return (5 * rgb[..., 0] + 9 * rgb[..., 1] + 2 * rgb[..., 2] + 8) // 16


def surface(frame, step, tolerance):
    h, w, _ = frame.shape
    padded = np.pad(frame, ((2 * step, 2 * step), (2 * step, 2 * step), (0, 0)), mode="edge")
    luminance = luma(padded)
    output = np.empty_like(frame)
    # Process stripes so memory consumption does not scale with 25 full images.
    for top in range(0, h, 96):
        bottom = min(h, top + 96)
        center = frame[top:bottom]
        colors, scores = [], []
        for row, col in ((0, 0), (0, 2), (2, 0), (2, 2)):
            total = np.zeros_like(center)
            lo = np.full(center.shape[:2], 255, dtype=frame.dtype)
            hi = np.zeros_like(lo)
            for y in range(row, row + 3):
                for x in range(col, col + 3):
                    ys = slice(top + y * step, bottom + y * step)
                    xs = slice(x * step, w + x * step)
                    total += padded[ys, xs]
                    np.minimum(lo, luminance[ys, xs], out=lo)
                    np.maximum(hi, luminance[ys, xs], out=hi)
            color = (total + 4) // 9
            colors.append(color)
            scores.append(2 * (hi - lo) + 3 * np.abs(color - center).max(axis=-1))
        colors = np.stack(colors, axis=2)
        scores = np.stack(scores, axis=2)
        best = scores.argmin(axis=2)
        best_color = np.take_along_axis(colors, best[..., None, None], axis=2)[:, :, 0, :]
        keep = scores <= scores.min(axis=2, keepdims=True) + tolerance
        mean = (np.where(keep[..., None], colors, best_color[:, :, None, :]).sum(axis=2) + 2) // 4
        outlier = np.abs(mean - center).max(axis=-1) > 24
        output[top:bottom] = np.where(outlier[..., None], (mean + center + 1) // 2,
                                      (7 * mean + center + 4) // 8)
    return output


def trunc_div(value, divisor):
    """VHDL integer division truncates negative values toward zero."""
    return np.sign(value) * (np.abs(value) // divisor)


def snap(value, step):
    return np.minimum(255, ((value + step // 2) // step) * step)


def tone(frame):
    # Work on stripes. Samples outside the image repeat the nearest border.
    height, width, _ = frame.shape
    radius = 4
    padded = np.pad(frame, ((radius, radius), (radius, radius), (0, 0)), mode="edge")
    output = np.empty(frame.shape, dtype=np.uint8)
    for top in range(0, height, 96):
        bottom = min(top + 96, height)
        center = frame[top:bottom]
        yc = luma(center)

        def at(dy, dx):
            return padded[radius + top + dy:radius + bottom + dy, radius + dx:radius + width + dx]

        near_sum = np.zeros_like(center)
        limit = 8 + yc // 16
        for dy, dx in ((-2, 0), (0, -2), (0, 2), (2, 0)):
            neighbor = at(dy, dx)
            keep = np.abs(neighbor - center).max(axis=-1) <= limit
            near_sum += np.where(keep[..., None], neighbor, center)
        near = (near_sum + 2) // 4
        yn = luma(near)
        north, south, west, east = (luma(at(dy, dx)) for dy, dx in
                                    ((-4, 0), (4, 0), (0, -4), (0, 4)))
        far = (north + south + west + east + 2) // 4
        edge = (np.abs(north - south) > 24) | (np.abs(west - east) > 24) | (np.abs(yc - far) > 12)

        base = np.clip(center + trunc_div(snap(yc, 16) - yc, 8)[..., None], 0, 255)
        yr = (yc + yn + 1) // 2
        refined_shift = trunc_div(yc - yn, 2) + trunc_div(snap(yr, 32) - yr, 8)
        refined = np.clip(near + refined_shift[..., None], 0, 255)
        blended = np.where(edge[..., None], center, (2 * base + 3 * refined + 2) // 5)

        ym = luma(blended)
        span = blended.max(axis=-1) - blended.min(axis=-1)
        warm = np.clip(2 * (blended[..., 0] - np.maximum(blended[..., 1], blended[..., 2])), 0, 64)
        cool = np.minimum(12, np.minimum(span // 2, ym // 16)) * (64 - warm) // 64
        balance = np.stack((-cool, cool // 4, cool), axis=-1)
        detail = np.where(edge, np.clip(trunc_div(yc - far, 2), -10, 10), 0)
        lift = np.select([ym < 64, ym < 128, ym < 192],
                         [ym // 2, 32 - (ym - 64) // 4, 16 - (ym - 128) // 2],
                         default=-((255 - ym + 2) // 4))
        dark = np.clip(np.minimum(ym, 128 - ym), 0, 64)
        lift += trunc_div((warm - 32) * dark, 256)
        lift -= np.minimum(np.maximum(0, ym - 192), 2 * (255 - ym)) // 2

        # Boost chroma on dark, warm surfaces and temper it on near-neutral highlights.
        gain = 80 + np.minimum(warm, np.clip(128 - ym, 0, 64)) // 2
        gain -= np.clip(np.minimum(64 - span, ym - 96), 0, 64)
        sat = trunc_div((blended - ym[..., None]) * (gain - 64)[..., None], 64)
        output[top:bottom] = np.clip(blended + (lift + detail)[..., None] + sat + balance, 0, 255)
    return output


def flatten3(frame):
    fine = surface(frame.astype(np.int16), 1, 20)
    return tone(surface(fine, 3, 14))


def read_rgb(path):
    with Image.open(path) as image:
        return np.asarray(image.convert("RGB"))


def check_shape(candidate, source, label):
    if candidate.shape != source.shape:
        raise SystemExit(f"{label} dimensions {candidate.shape} do not match {source.shape}")


def quality(label, candidate, reference):
    # Accumulate one row strip at a time and avoid materialising a float64 RGB frame.
    error_sum = squared_sum = 0
    for row in range(0, reference.shape[0], 96):
        difference = candidate[row:row + 96].astype(np.int32) - reference[row:row + 96]
        error_sum += int(np.abs(difference).sum(dtype=np.int64))
        squared_sum += int(np.square(difference).sum(dtype=np.int64))
    mse = squared_sum / reference.size
    psnr = 10 * log10(255**2 / mse) if mse else float("inf")
    print(f"{label} vs Designer6: RGB MAE={error_sum/reference.size:.3f}/255, PSNR={psnr:.3f} dB")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("decoded", help="decoded RGB stimulus BMP")
    parser.add_argument("actual", help="RTL output BMP captured by the AXI sink")
    parser.add_argument("--jpeg", help="optional original JPEG for decoder cross-check")
    parser.add_argument("--reference", help="optional same-size Designer6 target PNG for visual metrics")
    args = parser.parse_args()
    decoded = read_rgb(args.decoded)
    actual = read_rgb(args.actual)
    check_shape(actual, decoded, "RTL capture")
    if args.jpeg:
        original = read_rgb(args.jpeg)
        check_shape(original, decoded, "JPEG")
        error = np.abs(decoded.astype(np.int16) - original)
        print(f"JPEG decoder vs Pillow: mean={error.mean():.5f}, max={error.max()}/255")
        if error.max() > 4 or error.mean() > 0.3:
            raise SystemExit("JPEG decoder cross-check outside Filter_Num_1 tolerance")

    expected = flatten3(decoded)
    mismatched = np.any(expected != actual, axis=-1)
    count = int(np.count_nonzero(mismatched))
    if count:
        y, x = np.unravel_index(mismatched.argmax(), mismatched.shape)
        raise SystemExit(f"FAIL: {count}/{mismatched.size} pixels differ; first ({x},{y}): "
                         f"RTL {actual[y,x].tolist()}, oracle {expected[y,x].tolist()}")
    print(f"PASS: {mismatched.size:,} RTL pixels matched the integer raster model.")
    if args.reference:
        reference = read_rgb(args.reference)
        check_shape(reference, decoded, "Designer6 target")
        quality("Decoded input", decoded, reference)
        quality("Verified RTL", actual, reference)


if __name__ == "__main__":
    main()
