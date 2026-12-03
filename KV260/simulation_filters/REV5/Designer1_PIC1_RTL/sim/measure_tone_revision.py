"""Compare two sets of PIC1–PIC6 BMP captures and measure the five annotated regions."""
import argparse
import csv
from pathlib import Path

import numpy as np
from PIL import Image

# Evaluation masks in the original 2048 x 1152 frame. No coordinates enter the DUT.
REGIONS = (
    ("crown", 960, 25, 19, 17),
    ("outer hair", 699, 358, 31, 35),
    ("central hairline", 980, 296, 48, 44),
    ("upper-right hairline", 1496, 246, 48, 27),
    ("temple", 1576, 345, 18, 15),
)


def rgb(path):
    with Image.open(path) as im:
        return np.array(im.convert("RGB"), dtype=np.int16)


def compare_regions(frame, reference):
    yy, xx = np.ogrid[:frame.shape[0], :frame.shape[1]]
    error = abs(frame - reference).mean(axis=2)
    metrics = {"Designer1 whole RGB MAE": error.mean()}
    for name, x, y, rx, ry in REGIONS:
        mask = ((xx-x)/rx)**2 + ((yy-y)/ry)**2 < 1
        metrics[name + " RGB MAE"] = error[mask].mean()
    luminance = frame @ [0.2126, 0.7152, 0.0722]
    metrics["crown 5x5 luma gap"] = luminance[21:26,955:960].mean() - luminance[27:32,968:973].mean()
    return metrics


def neutral_metrics(source, frame):
    r, g, b = np.moveaxis(source, -1, 0)
    selected = ((r + 2*g + b + 2)//4 >= 160) & (np.ptp(source, axis=2) <= 12)
    result = {"bright neutral source pixels": int(selected.sum())}
    if selected.any():
        r,g,b = frame[selected].T
        result.update({"neutral mean R-G": (r-g).mean(), "neutral mean G-B": (g-b).mean(),
                       "neutral mean max-min": np.ptp(frame[selected], axis=1).mean()})
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, help="directory of previous PICn_filtered.bmp files")
    parser.add_argument("current", type=Path, help="directory of revised PICn_filtered.bmp files")
    parser.add_argument("csv", type=Path)
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    reference = rgb(project/"reference/Designer1_PIC1_2048x1152.jpg")
    with args.csv.open("w", encoding="utf-8", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["image", "measurement", "previous", "revised"])
        for i in range(1,7):
            stem = f"PIC{i}"
            source = rgb(project/"images"/(stem + (".JPG" if i==1 else ".jpg")))
            measures = []
            for folder in (args.previous, args.current):
                frame = rgb(folder/(stem+"_filtered.bmp"))
                if frame.shape != source.shape:
                    raise ValueError(f"Raster dimensions differ for {stem}")
                values = neutral_metrics(source, frame)
                if i == 1:
                    values.update(compare_regions(frame, reference))
                measures.append(values)
            for name in measures[0]:
                writer.writerow([stem, name, *[round(v[name],4) for v in measures]])


if __name__ == "__main__":
    main()
