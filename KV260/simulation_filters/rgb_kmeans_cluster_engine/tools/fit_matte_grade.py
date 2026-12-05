"""Fit the fixed PIC4 six-tone matte look from aligned camera/reference images.

Use the balanced RTL output and the artist reference for the same capture.
Every fifth spatial tile is withheld from estimation. Coordinates are used
only to choose training pixels. Inference uses local RGB alone.
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter

from matte_model import ROM_DIR, matte_address

BINS = 32**3


def holdout_mask(shape):
    y, x = np.indices(shape)
    return (3*(y//32) + x//32) % 5 == 0


def fit(camera, target, palette):
    train = ~holdout_mask(camera.shape[:2])
    address = matte_address(camera)[train]
    expected = target[train].astype(np.int32)
    sigma = (0.55, 0.70, 0.70)

    def smooth(values):
        return gaussian_filter(values.reshape(32,32,32).astype(np.float64), sigma,
                               mode="constant").ravel()

    hits = smooth(np.bincount(address, minlength=BINS))
    # A weighted median resists a second material at similar input RGB.
    def channel_median(channel):
        cum = np.zeros(BINS)
        result = np.zeros(BINS, np.int32)
        for v in range(0,256,4):
            bin_hits = smooth(np.bincount(address[(channel >> 2) == (v >> 2)], minlength=BINS))
            crosses = (cum < hits*0.5) & (cum+bin_hits >= hits*0.5)
            result[crosses] = v + 2
            cum += bin_hits
        return result

    pred = np.stack([channel_median(c) for c in expected.T], axis=1)
    closest = np.argmin(np.sum((pred[:,None,:]-palette[None,:,:])**2,axis=2),axis=1)
    grade5 = np.clip((pred*31+127)//255,0,31)
    # Pick a nearby RGB555 representative whose displayed color is closest to
    # the prediction. Plain RGB555 rounding can send a neutral wall into a
    # pinkish jacket slot a few RGB codes away. The hardware still performs
    # the final 30-way distance comparison on the expanded representative.
    grid = np.indices((32, 32, 32)).reshape(3, -1).T
    rgb8 = (grid << 3) | (grid >> 2)
    distances = np.sqrt(np.sum((rgb8[:,None,:]-palette[None,:,:])**2,axis=2)).astype(np.int32)
    winner = np.argmin(distances, axis=1)
    best = np.full(len(pred), np.iinfo(np.int32).max)
    chosen = grade5.copy()
    for dr in (-1,0,1):
        for dg in (-1,0,1):
            for db in (-1,0,1):
                candidate = np.clip(grade5 + (dr,dg,db), 0, 31)
                key = (candidate[:,0]<<10) | (candidate[:,1]<<5) | candidate[:,2]
                decoded = palette[winner[key]]
                score = 8*np.sum((decoded-pred)**2, axis=1) + np.sum((rgb8[key]-pred)**2,axis=1)
                use = score < best
                chosen[use] = candidate[use]
                best[use] = score[use]
    grade5 = chosen
    grade = (grade5[:,0]<<10) | (grade5[:,1]<<5) | grade5[:,2]
    skin = closest < 6
    grade[skin] = 0x8000 | (closest[skin]+1)

    # The capture covers a subset of the 32^3 domain. Extrapolate from
    # supported bins in the same luma/chroma coordinates for unseen pixels.
    supported = (hits >= 1.0).reshape(32,32,32)
    nearest = distance_transform_edt(~supported, sampling=(2,1,1),
                                     return_distances=False, return_indices=True)
    return grade.reshape(32,32,32)[tuple(nearest)].ravel()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("balanced",type=Path)
    parser.add_argument("reference",type=Path)
    parser.add_argument("--palette", type=Path, default=ROM_DIR / "matte_palette.hex",
                        help="30 distinct RGB888 words, darkest to lightest skin in slots 1..6")
    parser.add_argument("--output", type=Path, default=ROM_DIR)
    args = parser.parse_args()
    with Image.open(args.balanced) as src, Image.open(args.reference) as ref:
        camera = np.asarray(src.convert("RGB"))
        target = np.asarray(ref.convert("RGB").resize(src.size, Image.Resampling.LANCZOS))
    words = [bytes.fromhex(line.strip()) for line in args.palette.read_text().splitlines()]
    if len(words) != 30 or len(set(words)) != 30 or any(len(w) != 3 for w in words):
        parser.error("Palette must contain 30 distinct RRGGBB words.")
    palette = np.array([list(w) for w in words], dtype=np.int32)
    if np.any(np.diff(palette[:6] @ [77, 150, 29]) <= 0):
        parser.error("The first six skin tones must increase in luminance.")
    grade = fit(camera, target, palette)
    args.output.mkdir(parents=True,exist_ok=True)
    (args.output/"matte_class_map.hex").write_bytes("".join(f"{v:04X}\n" for v in grade).encode("ascii"))
    (args.output/"matte_palette.hex").write_bytes("".join(bytes(c).hex().upper()+"\n" for c in palette.tolist()).encode("ascii"))


if __name__ == "__main__":
    main()
