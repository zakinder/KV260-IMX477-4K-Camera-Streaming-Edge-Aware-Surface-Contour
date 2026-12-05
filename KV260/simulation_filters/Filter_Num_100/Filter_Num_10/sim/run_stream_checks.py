"""Check the RGB10 wrapper, then check every programmable radius-six window offset."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def replay_netlist(ghdl, nvc, folder, top):
    # Match the stream bench's physical maximum. The 53-wide stimulus crosses
    # into border padding at the upper limit of a non-power-of-two RAM.
    netlist = folder / "axis_flatten3_netlist.vhd"
    with netlist.open("wb") as output:
        subprocess.run([ghdl, "synth", "--std=08", "-gG_MAX_WIDTH=53", "-gG_MAX_HEIGHT=23",
                        "axis_flatten3"], cwd=folder, stdout=output, check=True)
    bench = ROOT / "tb" / (top + ".vhd")
    subprocess.run([nvc, "--std=2008", "-a", str(netlist), str(bench)], cwd=folder, check=True)
    subprocess.run([nvc, "--std=2008", "--ieee-warnings=off-at-0", "-e",
                    "-gG_STRESS=true", "-gG_DUMP=netlist.hex", top, "-r", top,
                    "--exit-severity=error"], cwd=folder, check=True)
    if (folder / "netlist.hex").read_bytes() != (folder / "stalled.hex").read_bytes():
        raise SystemExit("FAIL: synthesized RGB10 transfers differ from RTL")
    print("PASS: synthesized RGB10 transfers match RTL under stalls.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--synth", action="store_true",
                        help="also synthesize the stream bench's DUT in GHDL and replay it in NVC")
    args = parser.parse_args()
    ghdl = shutil.which(os.environ.get("GHDL", "ghdl"))
    if not ghdl:
        raise SystemExit("GHDL is required. Put ghdl on PATH or set GHDL to its executable.")
    nvc = shutil.which(os.environ.get("NVC", "nvc")) if args.synth else None
    if args.synth and not nvc:
        raise SystemExit("--synth requires NVC. Put nvc on PATH or set NVC to its executable.")
    manifest = (ROOT / "sim/sources.txt").read_text().splitlines()
    rtl = [str(ROOT / path) for path in manifest if path.startswith("rtl/")]
    top = "tb_flatten3_stream"
    window_top = "tb_multiscale_window"
    benches = [str(ROOT / "tb" / (name + ".vhd")) for name in (top, window_top)]
    with tempfile.TemporaryDirectory() as scratch:
        subprocess.run([ghdl, "-a", "--std=08", *rtl, *benches],
                       cwd=scratch, check=True)
        subprocess.run([ghdl, "-e", "--std=08", top], cwd=scratch, check=True)
        for stress, output in (("false", "continuous.hex"), ("true", "stalled.hex")):
            subprocess.run([ghdl, "-r", "--std=08", top, "-gG_STRESS=" + stress,
                            "-gG_DUMP=" + output, "--assert-level=error", "--ieee-asserts=disable-at-0"],
                           cwd=scratch, check=True)
        folder = Path(scratch)
        if (folder / "continuous.hex").read_bytes() != (folder / "stalled.hex").read_bytes():
            raise SystemExit("FAIL: continuous and stalled runs produced different output pixels")
        if args.synth:
            replay_netlist(ghdl, nvc, folder, top)
        subprocess.run([ghdl, "-e", "--std=08", window_top], cwd=scratch, check=True)
        for width, height in ((1, 1), (1, 10), (12, 1), (7, 13), (20, 18)):
            subprocess.run([ghdl, "-r", "--std=08", window_top,
                            f"-gG_WIDTH={width}", f"-gG_HEIGHT={height}",
                            "--assert-level=error", "--ieee-asserts=disable-at-0"],
                           cwd=scratch, check=True)
    print("PASS: RGB10 streams match and all five window geometries passed.")


if __name__ == "__main__":
    main()
