"""Fixed-point muted-matte grade, applied after the Filter 3 RGB8 output.

The input is an H×W×3 uint8 array. All weights are functions of the current
pixel only. The RTL contract for division by powers of two is signed arithmetic
right shift (mathematical floor), including for negative values.
"""
import numpy as np


def _scale(a, b, shift):
    """Rounded a*b/2**shift; midpoint ties go toward positive infinity."""
    return (a * b + (1 << (shift - 1))) >> shift


def grade(rgb):
    """Adjust near-neutral shadow tone and restore muted warm/sage colors."""
    if rgb.ndim != 3 or rgb.shape[2] != 3 or rgb.dtype != np.uint8:
        raise ValueError("grade expects an H x W x 3 uint8 RGB image")
    src = rgb.astype(np.int32)
    red, green, blue = src[..., 0], src[..., 1], src[..., 2]
    y = (red + 2 * green + blue + 2) >> 2
    chroma = np.ptp(src, axis=-1)
    rg = red - green
    gb = green - blue

    # Low-saturation dark regions receive smooth shadow compression.
    neutral = np.clip(24 - chroma, 0, 16)
    dark = np.clip(96 - y, 0, 32)
    shadow_mix = _scale(neutral, dark, 4)

    # In the midtones, a yellow-green pixel and a warm red pixel need
    # different luminance offsets to preserve their distinct colors.
    warm_weight = np.clip(rg, 0, 24)
    warm_signal = np.clip(4 * rg - 3 * gb, -32, 32)
    yellow_signal = np.clip(gb - ((y + 4) >> 3), 0, 32)
    tone_adjust = (_scale(warm_signal, warm_weight, 5)
                   + _scale(yellow_signal, 24 - warm_weight, 5))
    midtone = np.clip((160 - y) >> 3, -12, 12) + 4
    lift = midtone + _scale(8, tone_adjust, 4)
    delta = lift + _scale(shadow_mix, 30 + (y >> 3) - y - lift, 5)

    # Boost the blue separation of weak yellow-green colors. Warm colors
    # instead expand red slightly, tapering for already saturated skin.
    yellow = np.minimum(np.clip(gb, 0, 32), np.clip(((y + 2) >> 2) - gb, 0, 32))
    yellow = _scale(yellow, np.clip(24 - rg, 0, 32), 5)
    amber = np.minimum(np.clip(rg, 0, 32), np.clip(64 - rg, 0, 32))
    amber = _scale(amber, np.clip(gb, 0, 32), 5)
    rr = red + delta + _scale(amber, 4, 4)
    gg = green + delta - _scale(amber, 6, 4)
    bb = blue + delta - _scale(amber, 8, 4) - _scale(yellow, 24, 4)
    corrected = np.clip(np.stack((rr, gg, bb), axis=-1), 0, 255)
    return ((src + 3 * corrected + 2) >> 2).astype(np.uint8)


if __name__ == "__main__":
    import argparse
    from PIL import Image
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", help="Filter 3 output image, RGB8")
    parser.add_argument("output", help="Destination PNG or BMP")
    args = parser.parse_args()
    with Image.open(args.baseline) as im:
        result = grade(np.asarray(im.convert("RGB")))
    Image.fromarray(result).save(args.output)
