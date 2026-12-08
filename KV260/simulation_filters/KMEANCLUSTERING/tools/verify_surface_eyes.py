"""Check legacy portrait output (run --surface-portrait-legacy) against PIC99 and PIC1."""
from hashlib import sha256
from pathlib import Path
import csv
import re

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"
PIC1_GOLDEN = "99c0076e4024796b3ef0bdda662517da9c1c4be9b7b34525f132efc12432791b"
# Half-open coordinates in the aligned PIC4/PIC99 pair; evaluation only.
CROPS = {
    "Full frame": (0, 0, 2048, 1152),
    "Face crop": (300, 90, 1070, 835),
    "Hand crop": (1280, 460, 2048, 1152),
    "Eyes crop": (563, 375, 1040, 485),
    "Beard and mouth crop": (360, 745, 956, 1060),
    "Wall shadow crop": (1065, 650, 1290, 960),
}

def read_rgb(path):
    with Image.open(path) as image:
        assert image.size == (2048, 1152), path
        return np.asarray(image.convert("RGB"), dtype=np.int16)

def palette_histogram(path):
    with Image.open(path) as image:
        histogram = image.convert("RGB").getcolors(24)
        assert histogram and sum(n for n, _ in histogram) == 2048 * 1152, path
        return {rgb: n for n, rgb in histogram}

def verify():
    golden = (RESULTS / "PIC1_Filter1.bmp").read_bytes()
    assert sha256(golden).hexdigest() == PIC1_GOLDEN
    assert (RESULTS / "PIC1_SurfacePortraitLegacy.bmp").read_bytes() == golden
    target = read_rgb(ROOT / "reference/PIC99.webp")
    before_path = RESULTS / "previous/PIC4_SurfacePortrait.bmp"
    after_path = RESULTS / "PIC4_SurfacePortraitLegacy.bmp"
    old, new = read_rgb(before_path), read_rgb(after_path)
    grade = ROOT / "rtl/muted_matte_painterly_smoothing_filter/surface_matte_grade.vhd"
    entries = re.findall(r"^\s*\d+ => \(\s*(\d+),\s*(\d+),\s*(\d+)\)", grade.read_text(), re.M)
    lut = [tuple(map(int, color)) for color in entries]
    counts = palette_histogram(after_path)
    old_counts = palette_histogram(before_path)
    assert len(set(lut)) == len(lut) == 24 and set(lut) == set(counts)
    with (RESULTS / "PIC4_Palette_Counts.csv").open("w", newline="") as output:
        writer = csv.writer(output)
        writer.writerow(("Render", "RGB_hex", "R", "G", "B", "Pixels"))
        for render, colors, hist in (("Previous", sorted(old_counts), old_counts),
                                    ("PIC99 style", lut, counts)):
            for rgb in colors:
                writer.writerow((render, "#%02X%02X%02X" % rgb, *rgb, hist[rgb]))
    with (RESULTS / "PIC4_Reference_Error.csv").open("w", newline="") as output:
        writer = csv.writer(output)
        writer.writerow(("Region", "x0", "y0", "x1_exclusive", "y1_exclusive",
                         "Previous_RGB_MAE", "Updated_RGB_MAE"))
        for name, (x0, y0, x1, y1) in CROPS.items():
            box = np.s_[y0:y1, x0:x1]
            prev = np.abs(old[box] - target[box]).mean()
            revised = np.abs(new[box] - target[box]).mean()
            if name == "Wall shadow crop":
                # This almost-uniform patch already matches to about one RGB code.
                assert revised <= 1.1 and revised <= prev + 0.1, name
            else:
                assert revised < prev, name
            writer.writerow((name, x0, y0, x1, y1, f"{prev:.5f}", f"{revised:.5f}"))
            print(f"{name:22s} {prev:6.2f} -> {revised:6.2f}")
    weights = np.array([0.2126, 0.7152, 0.0722])
    for x_s, y_s, x_i, y_i in ((682, 400, 639, 401), (1011, 451, 974, 450)):
        sclera = np.s_[y_s-5:y_s+5, x_s-6:x_s+6]
        iris = np.s_[y_i-5:y_i+5, x_i-6:x_i+6]
        bright = (new[sclera] @ weights).mean()
        dark = (new[iris] @ weights).mean()
        reference_bright = (target[sclera] @ weights).mean()
        assert abs(bright - reference_bright) < 15
        assert bright - dark > 90 and dark < 65
        print(f"Sclera / iris mean luma: {bright:.1f} / {dark:.1f}")
    print(f"PASS: PIC1 bit-exact; {len(counts)} palette entries; {sum(counts.values()):,} PIC4 pixels")

if __name__ == "__main__":
    verify()
