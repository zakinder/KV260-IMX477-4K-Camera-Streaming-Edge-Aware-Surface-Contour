"""Bit-exact post-vote RGB reconstruction. Input is the baseline vote raster."""
import numpy as np
from PIL import Image


def reconstruct(image):
    rgb = np.asarray(image.convert("RGB"), dtype=np.int16)
    height, width = rgb.shape[:2]
    padded = np.pad(rgb, ((1, 1), (1, 1), (0, 0)), mode="edge")
    output = np.empty_like(rgb, dtype=np.uint8)
    # Bound intermediate memory for full camera frames.
    for start in range(0, height, 32):
        stop = min(start + 32, height)
        neighborhood = np.stack([padded[start+y:stop+y, x:x+width]
                                 for y in range(3) for x in range(3)])
        codes = neighborhood.astype(np.int32) @ [65536, 256, 1]
        counts = np.stack([np.sum(codes == code, axis=0) for code in codes])
        support = counts.max(axis=0)
        rows, cols = np.indices(support.shape)
        winner = neighborhood[counts.argmax(axis=0), rows, cols]
        center = neighborhood[4]
        compatible = np.max(np.abs(winner - center), axis=-1) <= 64
        blend = (4*center + neighborhood[1] + neighborhood[3]
                 + neighborhood[5] + neighborhood[7] + 4) // 8
        use_blend = (support <= 3) & (counts[4] <= 2)
        output[start:stop] = np.where(((support >= 5) & compatible)[..., None], winner,
                                      np.where(use_blend[..., None], blend, center))
    return Image.fromarray(output)
