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


FLAT, TEXTURED, CONTOUR, HAIRLINE = range(4)


def grade(rgb, detail):
    y = luma(rgb)
    # Signed exposure offset, piecewise linear with a protected white endpoint.
    lift = np.select([y < 32, y < 64, y < 96, y < 128, y < 192, y < 224],
                     [y // 2, 16 + (y - 32) * 3 // 8, 28 + (y - 64) // 8,
                      32 - (y - 96) * 3 // 8, 20 - (y - 128) * 9 // 16,
                      -16 - (y - 192) * 3 // 4], default=-40 + (y - 224) // 2)
    lift += 2 * np.maximum(0, y - 242)
    dark = np.clip(np.minimum(y, 128 - y), 0, 64)
    r, g, b = (rgb[..., ch] for ch in range(3))
    warm = np.clip(2 * (r - np.maximum(g, b)), 0, 64)
    green = np.clip(2 * g - r - b, 0, 24) // 2
    lift += trunc_div((warm - 32) * dark, 256) - np.minimum(dark, 2 * green) // 2

    span = rgb.max(axis=-1) - rgb.min(axis=-1)
    cool = np.minimum(12, np.minimum(span // 2, y // 16)) * (64 - warm) // 64
    balance = np.stack((green - cool, cool // 4 - green // 2, cool - green // 2), axis=-1)
    gain = 12 + 3 * np.minimum(warm, np.clip(128 - y, 0, 64)) // 8
    gain -= np.clip(np.minimum(64 - span, y - 96), 0, 64)
    chroma = trunc_div((rgb - y[..., None]) * gain[..., None], 64)
    # Restrict the extra warm-tone correction to non-neutral midtones.
    # A separate low-level lift acts only below code 64 and fades at black.
    opponent = 3 * g - r - 2 * b
    midtones = np.maximum(0, np.minimum(y - 64, 192 - y))
    budget = np.minimum(warm, 2 * midtones)
    trim = np.minimum(budget, 4 * np.maximum(0, opponent) + warm // 4)
    pink = np.minimum(budget, 4 * np.maximum(0, -opponent))
    shadow = np.maximum(0, np.minimum(y, 64 - y) - 2 * green)
    lift += shadow // 8 + pink // 8
    balance[..., 1] -= trim // 8
    balance[..., 2] -= trim // 4
    return np.clip(rgb + chroma + (lift + detail)[..., None] + balance, 0, 255)


def directional_response(center, at):
    """Return the strongest signed coherent ridge and dominant gradient magnitude."""
    yc = luma(center)
    best = np.zeros_like(yc)
    max_gradient = np.zeros_like(yc)
    lo, hi = yc.copy(), yc.copy()
    # The first axis wins exact ties. Each pair samples across a possible stroke.
    for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1)):
        ty, tx = dx, -dy

        def sample(along, across):
            return luma(at(along * ty + across * dy, along * tx + across * dx))

        left, right = sample(0, -1), sample(0, 1)
        gradient = np.abs(right - left)
        ridge = 2 * yc - left - right
        magnitude = np.abs(ridge)
        np.maximum(max_gradient, gradient, out=max_gradient)
        lo = np.minimum(lo, np.minimum(left, right))
        hi = np.maximum(hi, np.maximum(left, right))

        # Require the same signed ridge at both adjacent positions along the
        # stroke. A broad step or an isolated bright/dark speck fails this test.
        before, after = sample(-1, 0), sample(1, 0)
        before_ridge = 2 * before - sample(-1, -1) - sample(-1, 1)
        after_ridge = 2 * after - sample(1, -1) - sample(1, 1)
        agreement = np.minimum(np.sign(ridge) * before_ridge, np.sign(ridge) * after_ridge)
        tangent = np.maximum(np.abs(before - yc), np.abs(after - yc))
        eligible = ((magnitude >= 32) & (2 * gradient <= magnitude) &
                    (4 * tangent <= magnitude + 4) & (agreement >= 4) &
                    (4 * agreement >= magnitude))
        best = np.where(eligible & (magnitude > np.abs(best)), ridge, best)
    cmin, cmax = center.min(axis=-1), center.max(axis=-1)
    allowed = (lo > 3) & (hi < 252) & (cmin > 3) & (cmax < 252) & (cmax - cmin <= 96)
    return np.where(allowed, best, 0), max_gradient


def tone(frame, fine, broad, classes=None):
    height, width, _ = frame.shape
    radius = 4
    padded = np.pad(frame, ((radius, radius), (radius, radius), (0, 0)), mode="edge")
    output = np.empty(frame.shape, dtype=np.uint8)
    for top in range(0, height, 96):
        bottom = min(top + 96, height)
        center = frame[top:bottom]
        smoothed = (fine[top:bottom] + broad[top:bottom] + 1) // 2
        yc = luma(center)
        residual = yc - luma(smoothed)

        def at(dy, dx):
            return padded[radius + top + dy:radius + bottom + dy, radius + dx:radius + width + dx]

        near_sum = np.zeros_like(center)
        color_range = np.zeros_like(yc)
        for dy, dx in ((-2, 0), (0, -2), (0, 2), (2, 0)):
            neighbor = at(dy, dx)
            distance = np.abs(neighbor - center).max(axis=-1)
            np.maximum(color_range, distance, out=color_range)
            keep = distance <= 8 + yc // 16
            near_sum += np.where(keep[..., None], neighbor, center)
        near = (near_sum + 2) // 4
        north, south, west, east = (luma(at(dy, dx)) for dy, dx in
                                    ((-4, 0), (4, 0), (0, -4), (0, 4)))
        far_samples = (north, south, west, east, yc)
        luma_range = np.maximum.reduce(far_samples) - np.minimum.reduce(far_samples)
        ridge, gradient = directional_response(center, at)
        hairline = ridge != 0
        contour = ((gradient > 24) | (np.abs(north - south) > 24) | (np.abs(west - east) > 24) |
                      (np.abs(residual) > 12) | (color_range > 32))
        boundary = hairline | contour
        flat = ~boundary & (luma_range <= 10) & (color_range <= 12) & (np.abs(residual) <= 4)
        if classes is not None:
            classes[top:bottom] = np.select([hairline, contour, flat], [HAIRLINE, CONTOUR, FLAT], default=TEXTURED)

        weight = np.select([hairline, contour, flat], [8, 7, 0], default=1)[..., None]
        base = (weight * center + (8 - weight) * smoothed + 4) // 8
        yb = luma(base)
        q_base = np.where(flat, trunc_div(snap(yb, 16) - yb, 8), 0)
        base_candidate = np.clip(base + q_base[..., None], 0, 255)
        inner = np.where(flat[..., None], (near + 7 * base + 3) // 8, (near + base + 1) // 2)
        refined = np.where(boundary[..., None], base, (inner + base + 1) // 2)
        yr = luma(refined)
        q_refined = np.where(boundary, 0, trunc_div(snap(yr, 32) - yr, np.where(flat, 8, 16)))
        refined_candidate = np.clip(refined + q_refined[..., None], 0, 255)
        blended = (2 * base_candidate + 3 * refined_candidate + 2) // 5
        # Separate medium-scale shading from the fine, oriented ridge.
        medium = luma(fine[top:bottom]) - luma(broad[top:bottom])
        shadow = np.clip(np.minimum(64 - luma(smoothed), np.maximum.reduce(far_samples) - yc), 0, 8)
        detail = np.select([hairline, contour, flat],
                           [np.clip(trunc_div(ridge, 4), -18, 18) + shadow // 4,
                            np.clip(trunc_div(residual, 8), -3, 3) + shadow // 4, 0],
                           default=np.clip(trunc_div(medium, 4), -3, 3) + shadow // 8)
        output[top:bottom] = grade(blended, detail)
    return output


def flatten3(frame, classes=None):
    """Evaluate the RGB8 raster, optionally recording the tone's four local classes."""
    source = frame.astype(np.int16)
    fine = surface(source, 1, 20)
    broad = surface(source, 3, 14)
    return tone(source, fine, broad, classes)


def read_rgb(path):
    with Image.open(path) as image:
        return np.asarray(image.convert("RGB"))


def check_shape(candidate, source, label):
    if candidate.shape != source.shape:
        raise SystemExit(f"{label} dimensions {candidate.shape} do not match {source.shape}")


def rgb_error(candidate, reference):
    """Mean absolute channel error (0..255) and RGB PSNR (dB) for equal-size 8-bit rasters."""
    if candidate.shape != reference.shape:
        raise ValueError(f"RGB size mismatch: {candidate.shape} versus {reference.shape}")
    # Accumulate one row strip at a time and avoid materialising a float64 RGB frame.
    error_sum = squared_sum = 0
    for row in range(0, reference.shape[0], 96):
        difference = candidate[row:row + 96].astype(np.int32) - reference[row:row + 96]
        error_sum += int(np.abs(difference).sum(dtype=np.int64))
        squared_sum += int(np.square(difference).sum(dtype=np.int64))
    mse = squared_sum / reference.size
    psnr = 10 * log10(255**2 / mse) if mse else float("inf")
    return error_sum / reference.size, psnr


def quality(label, candidate, reference):
    mae, psnr = rgb_error(candidate, reference)
    print(f"{label} vs Designer6: RGB MAE={mae:.3f}/255, PSNR={psnr:.3f} dB")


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

    classes = np.empty(decoded.shape[:2], dtype=np.uint8)
    expected = flatten3(decoded, classes)
    mismatched = np.any(expected != actual, axis=-1)
    count = int(np.count_nonzero(mismatched))
    if count:
        y, x = np.unravel_index(mismatched.argmax(), mismatched.shape)
        raise SystemExit(f"FAIL: {count}/{mismatched.size} pixels differ; first ({x},{y}): "
                         f"RTL {actual[y,x].tolist()}, oracle {expected[y,x].tolist()}")
    print(f"PASS: {mismatched.size:,} RTL pixels matched the integer raster model.")
    flat, textured, contour, hairline = np.bincount(classes.ravel(), minlength=4)
    print(f"Model classes: {flat:,} flat, {textured:,} textured, {contour:,} contour, {hairline:,} hairline")
    if args.reference:
        reference = read_rgb(args.reference)
        check_shape(reference, decoded, "Designer6 target")
        quality("Decoded input", decoded, reference)
        quality("Verified RTL", actual, reference)


if __name__ == "__main__":
    main()
