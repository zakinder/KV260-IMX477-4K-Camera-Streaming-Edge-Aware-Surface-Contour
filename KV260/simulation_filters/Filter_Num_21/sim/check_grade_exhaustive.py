"""Check every possible input to the post-grade, using NumPy, GHDL and Verilator.

Run python sim/check_grade_exhaustive.py from a shell with both simulators and
a C++ toolchain on PATH. It writes 48 MiB of vectors under build/grade_exhaustive.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "model"))
from grade import grade


def main():
    work = PROJECT / "build" / "grade_exhaustive"
    work.mkdir(parents=True, exist_ok=True)

    # Send lexicographically ordered RGB, black through white. Each binary
    # triplet is the golden output for the color of that zero-based index.
    rgb = np.empty((256, 256, 3), dtype=np.uint8)
    rgb[..., 1] = np.arange(256, dtype=np.uint8)[:, None]
    rgb[..., 2] = np.arange(256, dtype=np.uint8)
    with (work / "all_rgb8_expected.bin").open("wb") as vectors:
        for red in range(256):
            rgb[..., 0] = red
            vectors.write(grade(rgb).tobytes())

    def run(*args, **kwargs):
        return subprocess.run(args, cwd=work, check=True, **kwargs)

    top = "designer10_grade_axis"
    run("ghdl", "-a", "--std=08", str(PROJECT / "rtl" / (top + ".vhd")))
    with (work / "grade_net.v").open("w") as netlist:
        run("ghdl", "--synth", "--std=08", "--out=verilog", top, stdout=netlist)
    run("verilator", "--cc", "--exe", "--build", "-j", "2", "-Wno-fatal",
        "--top-module", top, "grade_net.v", str(PROJECT / "sim" / "grade_exhaustive.cpp"))
    test = work / "obj_dir" / ("V" + top)
    print(run(str(test), capture_output=True, text=True).stdout, end="")


if __name__ == "__main__":
    main()
