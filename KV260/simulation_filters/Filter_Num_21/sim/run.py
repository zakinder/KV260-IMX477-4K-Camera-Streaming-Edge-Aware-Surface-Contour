"""Simulate the fusion RTL and check each accepted output pixel against the Python model."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
TOP = "tb_fusion"


def rgb(path):
    with Image.open(path) as image:
        return np.array(image.convert("RGB"))


def scores(actual, expected):
    if actual.shape != expected.shape:
        raise ValueError(f"Raster mismatch {actual.shape} vs {expected.shape}")
    error = actual.astype(np.int16) - expected
    different = np.any(error != 0, axis=2)
    count = int(different.sum())
    first = None
    if count:
        y, x = map(int, np.unravel_index(different.argmax(), different.shape))
        first = {"x": x, "y": y, "actual": actual[y, x].tolist(),
                 "expected": expected[y, x].tolist()}
    mse = float(np.square(error, dtype=np.float64).mean())
    return {
        "exact_pixels": int(different.size) - count, "different_pixels": count,
        "mae": float(np.abs(error).mean()), "mse": mse,
        "psnr_db": 10 * math.log10(255**2 / mse) if mse else "infinity",
        "worst_channel_error": int(np.abs(error).max()), "first_difference": first,
    }


def filelist(name):
    lines = (ROOT / name).read_text(encoding="utf-8").splitlines()
    return [ROOT / line.strip() for line in lines if line.strip() and not line.lstrip().startswith("#")]


def execute(cmd, build, log):
    command = list(map(str, cmd))
    print(" ".join(command), flush=True)
    log.write(" ".join(command) + "\n")
    success_marker = False
    with subprocess.Popen(command, cwd=build, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, errors="replace", bufsize=1) as process:
        for line in process.stdout:
            print(line.rstrip(), flush=True)
            log.write(line)
            if "FUSION_CAPTURE_OK" in line:
                success_marker = True
        if process.wait() != 0:
            raise RuntimeError(f"Command failed ({process.returncode}): {command[0]}")
    log.flush()
    return success_marker


def simulate(sim, width, height, stalls, build, log, smooth_pairs):
    sources = filelist("base_files.f") + filelist("rev6_files.f") + filelist("external_files.f")
    sources += filelist("fusion_files.f")
    if sim == "verilator":
        from netlist import simulate_netlist
        return simulate_netlist(width, height, stalls, build, log, sources, smooth_pairs=smooth_pairs)
    sources.append(ROOT / "sim/tb_fusion.vhd")
    generics = [f"-gG_WIDTH={width}", f"-gG_HEIGHT={height}", f"-gG_SMOOTH_PAIRS={smooth_pairs}",
                f"-gG_STALLS={str(stalls).lower()}"]
    if sim == "ghdl":
        flags = ["--std=08"]
        version = subprocess.check_output(["ghdl", "--version"], text=True)
        log.write(version)
        if "llvm" in version.lower() or "gcc" in version.lower():
            flags.append("-O2")
        execute(["ghdl", "-a", *flags, *sources], build, log)
        execute(["ghdl", "-e", *flags, TOP], build, log)
        return execute(["ghdl", "-r", *flags, TOP, *generics, "--assert-level=error",
                        "--ieee-asserts=disable-at-0", "--max-stack-alloc=0"], build, log)
    if sim == "nvc":
        common = ["nvc", "--std=2008", "--ieee-warnings=off-at-0"]
        execute([*common, "-a", *sources], build, log)
        execute([*common, "-e", *generics, TOP], build, log)
        return execute([*common, "-r", TOP, "--exit-severity=error"], build, log)
    execute(["vlib", "work"], build, log)
    execute(["vcom", "-2008", "-work", "work", *sources], build, log)
    tcl = "onerror {quit -code 2}; onbreak {quit -code 2}; run -all; quit -code 0"
    return execute(["vsim", "-c", "-onfinish", "exit", *generics, "work." + TOP, "-do", tcl],
                   build, log)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sim", choices=("auto", "ghdl", "nvc", "questa", "verilator"), default="auto")
    parser.add_argument("--input", type=Path, help="camera frame, decoded with Pillow; default is the packaged VHDL JPEG decode")
    parser.add_argument("--reference", type=Path, help="artwork to score, with the same framing as the input")
    parser.add_argument("--baseline", type=Path, help="expected base raster under the same exposure and boundary conditions")
    parser.add_argument("--expected", type=Path, help="independent expected final raster for exact comparison")
    parser.add_argument("--smoke", action="store_true", help="simulate a 128 by 72 center crop with stalls")
    parser.add_argument("--smooth-pairs", type=int, choices=(1, 2), default=2,
                        help="REV6 horizontal/vertical filter pairs; default 2")
    parser.add_argument("--stalls", action="store_true", help="vary input valid and downstream ready deterministically")
    parser.add_argument("--out-dir", type=Path, default=ROOT / "results")
    args = parser.parse_args()

    sim = args.sim
    if sim == "auto":
        programs = {"questa": "vsim", "ghdl": "ghdl", "nvc": "nvc"}
        order = ("questa", "ghdl", "nvc") if os.name == "nt" else ("ghdl", "nvc", "questa")
        sim = next((name for name in order if shutil.which(programs[name])), None)
        if sim is None:
            parser.error("Put a GHDL, NVC or Questa/ModelSim installation on PATH.")

    fixture = args.input is None
    path = (args.input or ROOT / "images/PIC1_decoded_3.bmp").resolve()
    source = rgb(path)
    ref_path = args.reference or (ROOT / "reference/Designer10.png" if fixture else None)
    base_path = args.baseline
    if base_path is None and fixture and not args.smoke:
        base_path = ROOT / "reference/PIC1_filter3_baseline.bmp"
    if args.smoke:
        h, w = source.shape[:2]
        if w < 128 or h < 72:
            parser.error("Smoke input must be at least 128 by 72.")
        y, x = (h - 72) // 2, (w - 128) // 2
        region = (slice(y, y + 72), slice(x, x + 128))
        source = source[region]
    h, w = source.shape[:2]
    if h > 65535 or w > 65535 or 20 * h * w + 1024 * w + 100000 >= 2**31:
        parser.error("Raster dimensions exceed the coordinate or testbench watchdog range.")
    build_root = ROOT / "build"
    build_root.mkdir(exist_ok=True)
    build = Path(tempfile.mkdtemp(prefix=f"{sim}_{w}x{h}_", dir=build_root))
    print("Run directory:", build, flush=True)
    source.tofile(build / "input.rgb")

    # Build both expected streams before invoking the simulator. The DUT gets only input.rgb.
    sys.path.insert(0, str(ROOT / "model"))
    from filter3_base import filter_rgb
    from grade import grade
    from rev6_smooth import smooth_rgb
    predicted_base = filter_rgb(source)
    predicted_final = smooth_rgb(grade(predicted_base), pairs=args.smooth_pairs)
    stalls = args.stalls or args.smoke
    start = time.monotonic()
    with (build / "transcript.log").open("w", encoding="utf-8") as log:
        if not simulate(sim, w, h, stalls, build, log, args.smooth_pairs):
            raise RuntimeError("Missing completion marker in transcript.log")
    duration = time.monotonic() - start

    captures = []
    for name in ("base", "result"):
        data = np.fromfile(build / (name + ".rgb"), dtype=np.uint8)
        if data.size != w * h * 3:
            raise ValueError(f"Invalid {name} capture length ({data.size} bytes)")
        captures.append(data.reshape(h, w, 3))
    base, out = captures
    report = {
        "simulator": sim, "width": w, "height": h, "source": path.name,
        "source_rgb_sha256": hashlib.sha256(source.tobytes()).hexdigest(),
        "captured_base_rgb_sha256": hashlib.sha256(base.tobytes()).hexdigest(),
        "captured_final_rgb_sha256": hashlib.sha256(out.tobytes()).hexdigest(),
        "smooth_pairs": args.smooth_pairs,
        "testbench": "meter then replay, check accepted stream markers/count and hold during stalls",
        "stalls_requested": stalls, "simulation_and_compile_wall_seconds": round(duration, 3),
        "base_vs_python_from_source": scores(base, predicted_base),
        "final_vs_python_from_source": scores(out, predicted_final),
    }
    exact_checks = ["base_vs_python_from_source", "final_vs_python_from_source"]
    if base_path:
        report["base_vs_supplied_baseline"] = scores(base, rgb(base_path))
        exact_checks.append("base_vs_supplied_baseline")
    if args.expected:
        report["final_vs_independent_expected"] = scores(out, rgb(args.expected))
        exact_checks.append("final_vs_independent_expected")
    if ref_path:
        target = rgb(ref_path)
        if args.smoke:
            target = target[region]
        report["artwork_base"] = scores(base, target)
        report["artwork_final"] = scores(out, target)

    serial = json.dumps(report, indent=2) + "\n"
    (build / "score.json").write_text(serial, encoding="utf-8")
    print(serial)
    if any(report[name]["different_pixels"] for name in exact_checks):
        print("Exact regression failed. Captures and score are in", build, file=sys.stderr)
        return 1
    stem = "PIC1" if fixture else path.stem
    if args.smooth_pairs == 1:
        stem += "_1pair"
    if stalls:
        stem += "_smoke" if args.smoke else "_stalled"
    args.out_dir.mkdir(parents=True, exist_ok=True)
    output = args.out_dir / (stem + "_filtered.bmp")
    Image.fromarray(out).save(output)
    (args.out_dir / (stem + "_score.json")).write_text(serial, encoding="utf-8")
    print("Validated output:", output)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        print("Simulation failed:", exc, file=sys.stderr)
        sys.exit(2)
