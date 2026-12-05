"""The REV6 three-tap range-gated smoother, horizontal then vertical."""
import numpy as np


def smooth_rgb(rgb, pairs=2):
    """Apply one or two horizontal/vertical pairs; use the center at image borders."""
    if pairs not in (1, 2):
        raise ValueError("Expected one or two horizontal/vertical pairs")
    image = np.asarray(rgb)
    if image.ndim != 3 or image.shape[2] != 3 or image.dtype != np.uint8:
        raise ValueError("Expected an H x W x 3 uint8 RGB image")
    if min(image.shape[:2]) == 0:
        raise ValueError("Image must contain at least one row and column")
    pixels = image.astype(np.int16)
    for axis in (1, 0) * pairs:
        positions = np.arange(pixels.shape[axis])
        left = np.take(pixels, np.maximum(0, positions-1), axis=axis)
        right = np.take(pixels, np.minimum(positions[-1], positions+1), axis=axis)
        left_valid = np.max(np.abs(left-pixels), axis=2, keepdims=True) <= 16
        right_valid = np.max(np.abs(right-pixels), axis=2, keepdims=True) <= 16
        left = np.where(left_valid, left, pixels)
        right = np.where(right_valid, right, pixels)
        pixels = (left + 2*pixels + right + 2) // 4
    return pixels.astype(np.uint8)
