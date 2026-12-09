"""Check a 960x540 RTL matte capture against the paired PIC4 reference."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

RASTER = (960, 540)
# Interior regions in the supplied PIC4 framing. Polygons exclude eyes, lips,
# facial hair, finger boundaries and wall. Used only for offline evaluation.
FACE = [
    [(230, 51), (331, 49), (368, 74), (476, 76), (509, 100), (510, 139), (489, 147),
     (402, 143), (363, 137), (247, 125), (210, 139)],
    [(193, 197), (230, 198), (272, 219), (312, 224), (363, 203), (365, 247),
     (309, 274), (256, 303), (219, 294), (183, 250)],
    [(372, 204), (383, 195), (394, 217), (396, 271), (388, 292), (369, 287)],
    [(451, 249), (475, 239), (494, 226), (479, 318), (450, 311)],
]
HAND = [
    [(611, 319), (618, 307), (630, 308), (736, 415), (716, 436)],
    [(688, 237), (694, 222), (710, 222), (778, 372), (753, 383)],
    [(756, 240), (762, 224), (777, 225), (852, 372), (822, 371)],
    [(853, 274), (859, 258), (871, 259), (934, 390), (902, 378)],
    [(761, 420), (812, 397), (908, 411), (950, 429), (950, 531), (756, 531)],
]
WALL = np.s_[30:115, 690:900]
BROWS = ((318, 165), (460, 175))
GAPS = ((700, 345), (741, 242), (813, 250))


def mask_for(polygons):
    mask = Image.new("1", RASTER)
    draw = ImageDraw.Draw(mask)
    for polygon in polygons:
        draw.polygon(polygon, fill=1)
    return np.asarray(mask)


def read_image(path, resize=False):
    with Image.open(path) as im:
        im = im.convert("RGB")
        if resize:
            im = im.resize(RASTER, Image.Resampling.LANCZOS)
        if im.size != RASTER:
            raise ValueError(f"Expected 960x540 capture: {path}")
        return np.asarray(im, dtype=np.int16)


def read_palette(path):
    words = [bytes.fromhex(line.strip()) for line in path.read_text().splitlines()]
    if len(words) != 30 or len(set(words)) != 30 or any(len(w) != 3 for w in words):
        raise ValueError("Expected 30 distinct RGB888 palette entries")
    return np.asarray([list(word) for word in words], dtype=np.int16)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    parser.add_argument("reference", type=Path)
    parser.add_argument("palette", type=Path, help="slots 1 through 6 hold skin tones")
    args = parser.parse_args()
    actual = read_image(args.capture)
    target = read_image(args.reference, resize=True)
    palette = read_palette(args.palette)

    slots = np.zeros(actual.shape[:2], dtype=np.uint8)
    for slot, color in enumerate(palette, 1):
        slots[np.all(actual == color, axis=2)] = slot
    face, hand = mask_for(FACE), mask_for(HAND)
    counts = np.bincount(slots[face | hand], minlength=31)
    error = np.abs(actual - target).mean(axis=2)
    print(f"Mean absolute RGB error (0..255): frame {error.mean():.2f}, "
          f"face {error[face].mean():.2f}, hand {error[hand].mean():.2f}, wall {error[WALL].mean():.2f}")
    print("Skin-slot counts in face and hand interiors:", counts[1:7].tolist())
    passed = not np.any(slots == 0) and np.all(counts[1:7] > 0)
    passed &= error.mean() <= 16  # paired reference, 8-bit codes per channel
    for name, region in (("Face", face), ("Hand", hand)):
        coverage = np.mean((slots[region] >= 1) & (slots[region] <= 6))
        print(f"{name} interior assigned to skin slots: {coverage:.1%}")
        passed &= coverage >= 0.90
    wall_slots = np.bincount(slots[WALL].ravel(), minlength=31)
    print(f"Wall fraction in most frequent slot: {wall_slots.max()/wall_slots.sum():.1%}")
    passed &= wall_slots.max()/wall_slots.sum() >= 0.95
    for name, points in (("Eyebrow", BROWS), ("Finger gap", GAPS)):
        for x, y in points:
            patch = np.s_[y-2:y+3, x-2:x+3]
            out_rgb = np.median(actual[patch], axis=(0, 1)).astype(int)
            ref_rgb = np.median(target[patch], axis=(0, 1)).astype(int)
            print(f"{name} ({x},{y}): output {out_rgb.tolist()}, target {ref_rgb.tolist()}")
            passed &= np.max(np.abs(out_rgb-ref_rgb)) <= 20
    if not passed:
        raise SystemExit("PIC4 matte acceptance failed")
    print("PIC4_MATTE_PASS")


if __name__ == "__main__":
    main()
