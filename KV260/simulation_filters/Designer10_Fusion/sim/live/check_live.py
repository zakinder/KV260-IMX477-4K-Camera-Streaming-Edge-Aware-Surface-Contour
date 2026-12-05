"""Run the three-frame live regression with GHDL on PATH and Python/NumPy."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "model"))
from filter3_base import filter_rgb, meter
from grade import grade
from rev6_smooth import smooth_rgb


def main():
    # Changing both chromatic bias and brightness distinguishes frame ownership
    # of the selected gains, including the unmetered first frame after reset.
    offsets = [(138, 126, 116), (46, 63, 70), (105, 101, 99)]
    height, width = 48, 64
    y, x = np.indices((height, width))
    texture = (3*x + 2*y + 19*(x//13) + 7*(y//9)) % 37 - 18
    frames = [np.stack([np.clip(base + np.roll(texture, k*i, axis=1), 0, 255)
                        for k, base in enumerate(colour)], axis=-1).astype(np.uint8)
              for i, colour in enumerate(offsets, 1)]
    settings = (np.full(3, 256), 0)
    vectors = []
    measurements = []
    for frame in frames:
        base = filter_rgb(frame, settings=settings)
        final = smooth_rgb(grade(base), pairs=2)
        next_settings = meter(frame)
        # The fixture must detect accidentally applying current-frame metering.
        wrong = filter_rgb(frame, settings=next_settings)
        distinguishable = int(np.any(base != wrong, axis=2).sum())
        assert distinguishable > 0
        measurements.append({"applied_gain_q8": settings[0].tolist(), "applied_lift": settings[1],
                             "different_base_pixels_if_self_metered": distinguishable,
                             "base_rgb_sha256": hashlib.sha256(base.tobytes()).hexdigest(),
                             "final_rgb_sha256": hashlib.sha256(final.tobytes()).hexdigest()})
        vectors.append((frame, base, final))
        settings = next_settings
    build = ROOT / "build"
    build.mkdir(exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix="live_", dir=build))
    for i, name in enumerate(("input", "expected_base", "expected_final")):
        np.stack([v[i] for v in vectors]).tofile(run / (name + ".rgb"))
    sources = []
    for manifest in ("base_files.f", "rev6_files.f", "external_files.f", "fusion_files.f"):
        sources.extend(ROOT / f for f in (ROOT / manifest).read_text().splitlines()
                       if f.strip() and not f.lstrip().startswith("#"))
    top = "tb_live"
    subprocess.run(["ghdl", "-a", "--std=08", *sources, Path(__file__).with_name("tb_live.vhd").resolve()],
                   cwd=run, check=True)
    subprocess.run(["ghdl", "-e", "--std=08", top], cwd=run, check=True)
    sim = subprocess.run(["ghdl", "-r", "--std=08", top, "--assert-level=error",
                          "--ieee-asserts=disable-at-0", "--max-stack-alloc=0"],
                         cwd=run, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(sim.stdout, end="")
    sim.check_returncode()
    match = re.search(r"LIVE_PASS inputs=(\d+) base=(\d+) final=(\d+) bubbles=(\d+) output_stalls=(\d+) cycles=(\d+)", sim.stdout)
    if not match:
        raise RuntimeError("The scoreboard completion marker was absent")
    counts = dict(zip(("inputs","base","final","bubbles","output_stalls","cycles"), map(int,match.groups())))
    result = {"resolution":[width,height], "meter_only":False, "smooth_pairs":2, "frames":measurements,
              "accepted_and_checked":counts, "mismatched_base_or_final_pixels":0,
              "marker_errors":0, "stability_violations":0,
              "numeric_std_metavalue_warnings":sim.stdout.count("metavalue detected")}
    (run/"report.json").write_text(json.dumps(result,indent=2)+"\n")
    print(run/"report.json")


if __name__ == "__main__":
    main()
