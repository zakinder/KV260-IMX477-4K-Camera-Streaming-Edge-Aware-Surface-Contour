"""Compare the staged surface pass with its pre-refactor RTL on every GHDL clock."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

FILTER = Path(__file__).resolve().parents[1]
REVISION = "d6b44ebc729c2de9ab386f0efd2a4a3398484b31"
RTL_PATH = "KV260/simulation_filters/Filter_Num_10/rtl"
ORIGINAL_FILES = ["pic2_types.vhd", "axis_window5.vhd", "axis_surface_pass.vhd"]
CASES = [(37, 17, 1, 20), (37, 17, 3, 14), (1, 1, 3, 14), (1, 11, 1, 20),
         (13, 1, 3, 14), (17, 19, 6, 0), (16, 18, 1, 1275)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline-rtl", type=Path, metavar="DIR",
                        help="pre-refactor rtl directory, for copies without Git history")
    args = parser.parse_args()
    ghdl = shutil.which(os.environ.get("GHDL", "ghdl"))
    if not ghdl:
        parser.exit(1, "GHDL is required. Put ghdl on PATH or set GHDL to its executable.\n")
    with tempfile.TemporaryDirectory() as temp:
        scratch = Path(temp)
        if args.baseline_rtl:
            baseline = args.baseline_rtl.resolve()
        else:
            git = shutil.which("git")
            if not git:
                parser.exit(1, "Git is required to extract the baseline, or pass --baseline-rtl DIR.\n")
            baseline = scratch / "original"
            baseline.mkdir()
            for name in ORIGINAL_FILES:
                result = subprocess.run([git, "show", f"{REVISION}:{RTL_PATH}/{name}"],
                                        cwd=FILTER, capture_output=True)
                if result.returncode:
                    parser.exit(1, f"Could not read {name} at {REVISION[:12]}. "
                                "Use a checkout with history or pass --baseline-rtl DIR.\n")
                (baseline / name).write_bytes(result.stdout)
        for name in ORIGINAL_FILES:
            if not (baseline / name).is_file():
                parser.exit(1, f"Missing original RTL file: {baseline / name}\n")

        def run(*command):
            subprocess.run([ghdl, *command], cwd=scratch, check=True)

        run("-a", "--std=08", "--work=baseline", *(baseline / name for name in ORIGINAL_FILES))
        sources = (FILTER / "sim" / "sources.txt").read_text().splitlines()
        pass_index = sources.index("rtl/axis_surface_pass.vhd")
        run("-a", "--std=08", *(FILTER / name for name in sources[:pass_index+1]),
            FILTER / "tb" / "tb_surface_equivalence.vhd")
        run("-e", "--std=08", "tb_surface_equivalence")
        for width, height, spacing, tolerance in CASES:
            run("-r", "--std=08", "tb_surface_equivalence", f"-gG_WIDTH={width}",
                f"-gG_HEIGHT={height}", f"-gG_SPACING={spacing}", f"-gG_TOLERANCE={tolerance}",
                "--assert-level=error", "--ieee-asserts=disable-at-0")
    print("PASS: all seven surface configurations matched the baseline cycle by cycle.")


if __name__ == "__main__":
    main()
