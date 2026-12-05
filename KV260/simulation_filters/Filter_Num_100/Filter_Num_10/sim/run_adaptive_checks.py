"""Check adaptive class selection and the neutral response through the stalled RGB10 wrapper."""
from pathlib import Path
import sys
import tempfile

import numpy as np
from PIL import Image

from run_ghdl import run

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from check_pixels import CONTOUR, FLAT, HAIRLINE, TEXTURED, flatten3, read_rgb


def stimulus():
    # Tiles align to JPEG blocks. The sample eight pixels inside each tile is
    # beyond the widest six-pixel radius of the shared RGB window.
    levels = np.arange(256, dtype=np.uint8).reshape(16, 16)
    grid = levels.repeat(16, axis=0).repeat(16, axis=1)
    image = np.full((304, 256, 3), 96, dtype=np.uint8)
    image[48:] = grid[..., None]
    for x in range(16, 40):
        image[:24, x] = 72 + 2 * (x - 16)
    # Both colors have the same integer luminance. An RGB-only edge must survive.
    image[:24, 40:56] = (80, 90, 100)
    image[:24, 56:] = (134, 60, 100)
    # Flat midtones on opposite sides of the local opponent-color correction.
    image[:24, 96:120] = (146, 108, 64)
    image[:24, 120:144] = (153, 93, 90)
    image[24:48] = 128
    image[34:36, 18:20] = 218
    image[34:36, 60:62] = 38
    # Four one-pixel strokes at both polarities, plus clipping, chroma and
    # isolated-point controls. Keep them away from the neutral ramp below.
    for i, (dy, dx) in enumerate(((1, 0), (0, 1), (1, 1), (1, -1))):
        for j, value in enumerate((192, 64)):
            cx = 84 + 38 * i + j * 15
            for k in range(-6, 7):
                image[35 + k*dy, cx + k*dx] = value
    image[28:43, 228] = (242, 75, 28)
    image[28:43, 238] = 255
    image[35, 249] = 190
    return image


def main():
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        input_path = work / "diagnostic.jpg"
        output_path = work / "filtered.bmp"
        decoded_path = work / "decoded.bmp"
        Image.fromarray(stimulus()).save(input_path, quality=100, subsampling=0)
        run(input_path, output_path, work, decoded=decoded_path, stalls=True)
        decoded, actual = read_rgb(decoded_path), read_rgb(output_path)
    classes = np.empty(decoded.shape[:2], dtype=np.uint8)
    expected = flatten3(decoded, classes=classes)
    np.testing.assert_array_equal(actual, expected, err_msg="RTL differs from the adaptive raster model")
    # Flat field, shallow gray ramp, near-equal-luma color edge, bright and dark impulses.
    probes = ((8, 8, FLAT), (8, 27, TEXTURED), (8, 55, CONTOUR),
              (34, 18, CONTOUR), (34, 60, CONTOUR), (12, 108, FLAT), (12, 132, FLAT))
    probes += tuple((35, 84 + 38*i + 15*j, HAIRLINE) for i in range(4) for j in range(2))
    probes += ((35, 228, CONTOUR), (35, 238, CONTOUR), (35, 249, CONTOUR))
    for y, x, label in probes:
        if classes[y, x] != label:
            raise SystemExit(f"At ({x},{y}) expected class {label}, got {classes[y, x]}")
    points = np.s_[56::16, 8::16]
    levels = np.arange(256, dtype=np.uint8)
    np.testing.assert_array_equal(decoded[points].reshape(256, 3), np.repeat(levels[:, None], 3, axis=1))
    np.testing.assert_array_equal(classes[points], np.full((16, 16), FLAT, dtype=np.uint8))
    tones = actual[points].reshape(256, 3).astype(np.int16)
    np.testing.assert_array_equal(tones, np.repeat(tones[:, :1], 3, axis=1), err_msg="neutral cast")
    np.testing.assert_array_equal(tones[[0, -1], 0], [0, 255], err_msg="black or white endpoint")
    if np.any(np.diff(tones[:, 0]) < 0):
        raise SystemExit(f"Neutral response decreased after input {np.where(np.diff(tones[:, 0]) < 0)[0]}")
    print(f"PASS: all {classes.size:,} stalled RTL pixels agree, all {len(probes)} class probes passed, "
          f"and the 256-level neutral response is monotonic from {tones[0, 0]} to {tones[-1, 0]}.")


if __name__ == "__main__":
    main()
