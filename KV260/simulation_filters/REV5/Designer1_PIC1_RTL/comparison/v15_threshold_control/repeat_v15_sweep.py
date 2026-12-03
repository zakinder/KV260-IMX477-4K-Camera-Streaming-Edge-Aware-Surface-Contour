"""Repeat the archived v15 T_R-only control from the original extracted v15 project.

Example on Windows with Questa on PATH (remove --thresholds to run all 13):
  py -3 repeat_v15_sweep.py --project "C:/pic1/v15/Designer1_PIC1_RTL" --simulator questa --thresholds 5 6 16
Place threshold_sweep.csv beside this script or supply --table. Requires Python,
Pillow, NumPy and one of Questa/ModelSim, NVC or GHDL. Each selected setting
runs the complete source frame. Optional --keep stores each verified BMP.
"""
import argparse
import csv
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

RTL_SHA = "ec5a38c153ac6d5c1d41c965570fe875ad944e21f8fc57877e41f9454636da9f"
SOURCE_SHA = "0e1294c8109ae68d1f0588d48617917cbc80ad471d57dfae88708e64d3975e32"
GENERIC = "G_REGION_TRACK_THRESHOLD : positive range 1 to 64 := 6;"


def file_sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_sources(project):
    # Hash manifest order, names and LF-normalized VHDL source text.
    rtl = project / "rtl"
    digest = hashlib.sha256()
    for line in (rtl / "files.f").read_text(encoding="utf-8").splitlines():
        name = line.partition("#")[0].strip()
        if name:
            source = (rtl / name).read_text(encoding="utf-8")
            digest.update(name.encode() + b"\0" + source.encode() + b"\0")
    if digest.hexdigest() != RTL_SHA:
        raise ValueError("Expected the original v15 four-band RTL project. RTL manifest hash differs.")
    if file_sha(project / "images" / "PIC1.bmp") != SOURCE_SHA:
        raise ValueError("The original v15 images/PIC1.bmp is required.")


def simulate(simulator, project, scratch):
    source = project / "images" / "PIC1.bmp"
    if simulator == "questa":
        # An explicit source path and empty reference directory select capture only.
        # Copy into the temporary project to keep Tcl paths independent of quoting.
        (scratch / "images").mkdir(exist_ok=True)
        temp_source = scratch / "images" / "PIC1.bmp"
        if not temp_source.exists():
            shutil.copyfile(source, temp_source)
        command = ["vsim", "-c", "-do", "do sim/run_questa.do {images/PIC1.bmp}"]
        output = scratch / "results" / "PIC1_filtered.bmp"
    else:
        output = scratch / "capture.bmp"
        command = [sys.executable, str(scratch / "sim" / "run.py"), "--simulator", simulator,
                   "--input", str(source), "--output", str(output), "--no-reference"]
    if output.exists():
        output.unlink()
    subprocess.run(command, cwd=scratch, check=True)
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project", required=True, type=Path, help="Original extracted v15 project")
    parser.add_argument("--table", type=Path, default=Path(__file__).with_name("threshold_sweep.csv"))
    parser.add_argument("--thresholds", nargs="+", type=int, choices=range(5,18), default=list(range(5,18)))
    parser.add_argument("--simulator", choices=("auto","questa","nvc","ghdl"), default="auto")
    parser.add_argument("--keep", type=Path, help="Optional directory for TR5.bmp through TR17.bmp")
    args = parser.parse_args()
    project = args.project.resolve()
    check_sources(project)
    with args.table.open(newline="", encoding="utf-8") as stream:
        rows = {int(row["TR"]): row for row in csv.DictReader(stream)}
    if any(t not in rows for t in args.thresholds):
        raise ValueError("The CSV does not contain all selected T_R rows.")
    simulator = args.simulator
    if simulator == "auto":
        simulator = next((name for name, cmd in (("questa","vsim"),("nvc","nvc"),("ghdl","ghdl"))
                          if shutil.which(cmd)), None)
        if simulator is None:
            raise ValueError("Place a VHDL simulator on PATH or select --simulator.")
    if args.keep:
        args.keep.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="pic1-v15-tr-") as directory:
        scratch = Path(directory)
        shutil.copytree(project / "rtl", scratch / "rtl")
        (scratch / "sim").mkdir()
        for name in ("run.py","run_questa.do","questa_io.py","tb_axis_portrait_filter.vhd"):
            shutil.copyfile(project / "sim" / name, scratch / "sim" / name)
        top = scratch / "rtl" / "axis_portrait_filter.vhd"
        original = top.read_text(encoding="utf-8")
        if original.count(GENERIC) != 1:
            raise ValueError("Expected one v15 region-threshold generic.")
        for threshold in args.thresholds:
            print(f"Simulating original v15 with T0=4, TR={threshold}, TC=18 ({simulator})", flush=True)
            top.write_text(original.replace(GENERIC, GENERIC.replace(":= 6;", f":= {threshold};")),
                           encoding="utf-8")
            output = simulate(simulator, project, scratch)
            actual = file_sha(output)
            if actual != rows[threshold]["file_sha256"]:
                raise ValueError(f"T_R={threshold}: expected {rows[threshold]['file_sha256']}, obtained {actual}")
            print(f"T_R={threshold} verified BMP SHA-256 {actual}", flush=True)
            if args.keep:
                shutil.copyfile(output, args.keep / f"TR{threshold}.bmp")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(str(exc))
