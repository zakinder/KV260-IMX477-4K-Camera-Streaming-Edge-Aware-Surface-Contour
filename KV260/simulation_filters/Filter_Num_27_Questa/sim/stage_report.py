"""Verify the captured index and RGB streams and score corresponding pixel locations."""
import csv
from pathlib import Path
import numpy as np
from PIL import Image


def report(directory, output, target_file, baseline_file, palette_file):
    width, height = output.size
    def raster(name):
        data = (directory / name).read_bytes()
        if len(data) != width*height*3:
            raise ValueError(f"{name}: incomplete trace ({len(data)} bytes)")
        return np.frombuffer(data, np.uint8).reshape(height, width, 3)

    classifier = raster("classifier.rgb")
    ids = np.fromfile(directory/"index.u16le", dtype="<u2")
    palette = np.array([int(s, 16) for s in Path(palette_file).read_text().split()], np.uint32)
    if ids.size != width*height or ids.max() >= len(palette):
        raise ValueError("Invalid palette index trace")
    packed = classifier.astype(np.uint32) @ [65536, 256, 1]
    if not np.array_equal(palette[ids].reshape(height, width), packed):
        raise ValueError("Classifier and palette index traces disagree")
    vote = raster("vote.rgb")
    with Image.open(baseline_file) as expected:
        if not np.array_equal(vote, np.asarray(expected.convert("RGB"))):
            raise ValueError("Pre-reconstruction vote differs from its mode-specific golden")
    with Image.open(target_file) as image:
        target = np.asarray(image.convert("RGB"), dtype=np.int16)
    previous = None
    rows = []
    (directory/"output.rgb").write_bytes(output.tobytes())
    for stage, rgb in [("classifier", classifier), ("median", raster("median.rgb")),
                       ("vote", vote), ("output", np.asarray(output))]:
        difference = np.abs(rgb.astype(np.int16) - target)
        exact = np.all(difference == 0, axis=-1)
        rows.append(dict(stage=stage, pixels=exact.size, exact_pixels=int(exact.sum()),
                         exact_percent=f"{100*exact.mean():.6f}", rgb8_mae=f"{difference.mean():.6f}",
                         recovered_since_previous="" if previous is None else int((exact & ~previous).sum()),
                         lost_since_previous="" if previous is None else int((previous & ~exact).sum())))
        Image.fromarray(rgb).save(directory/f"{stage}.png")
        previous = exact
    with (directory/"stage_comparison.csv").open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
