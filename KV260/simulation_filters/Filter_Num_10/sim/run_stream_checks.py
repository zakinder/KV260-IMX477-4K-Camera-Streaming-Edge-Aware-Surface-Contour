"""Run the RGB10 board wrapper self-check twice and compare every output transfer."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    ghdl = shutil.which(os.environ.get("GHDL", "ghdl"))
    if not ghdl:
        raise SystemExit("GHDL is required. Put ghdl on PATH or set GHDL to its executable.")
    manifest = (ROOT / "sim/sources.txt").read_text().splitlines()
    rtl = [str(ROOT / path) for path in manifest if path.startswith("rtl/")]
    top = "tb_flatten3_stream"
    with tempfile.TemporaryDirectory() as scratch:
        subprocess.run([ghdl, "-a", "--std=08", *rtl, str(ROOT / "tb" / (top + ".vhd"))],
                       cwd=scratch, check=True)
        subprocess.run([ghdl, "-e", "--std=08", top], cwd=scratch, check=True)
        for stress, output in (("false", "continuous.hex"), ("true", "stalled.hex")):
            subprocess.run([ghdl, "-r", "--std=08", top, "-gG_STRESS=" + stress,
                            "-gG_DUMP=" + output, "--assert-level=error", "--ieee-asserts=disable-at-0"],
                           cwd=scratch, check=True)
        folder = Path(scratch)
        if (folder / "continuous.hex").read_bytes() != (folder / "stalled.hex").read_bytes():
            raise SystemExit("FAIL: continuous and stalled runs produced different output pixels")
    print("PASS: all continuous and stalled RGB10 transfers match.")


if __name__ == "__main__":
    main()
