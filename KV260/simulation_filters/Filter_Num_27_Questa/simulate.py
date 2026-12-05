"""Simulate Filter_Num_25_Questa and compare the bundled numbered images with their reference JPEGs."""
import argparse
import csv
import io
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from collections import defaultdict
from pathlib import Path

import numpy as np
from PIL import Image, JpegImagePlugin

ROOT = Path(__file__).resolve().parent
TOP = "tb_axis_vector_matte"
PROFILES = {"portrait": 0, "chart": 1, "low-key": 2}


def get_args():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", nargs="?", type=Path, help="optional single input JPEG, including a new scene")
    group = cli.add_mutually_exclusive_group()
    group.add_argument("--pic", type=int, nargs="+", metavar="N")
    group.add_argument("--all", action="store_true", help="process PIC1 through PIC12")
    cli.add_argument("--images", "--inputs", type=Path,
                     help="original JPEG directory (default: bundled images/)")
    cli.add_argument("--references", type=Path,
                     help="reference ZIP or directory (default: reference/ for bundled PIC1 through PIC12)")
    cli.add_argument("--fast-chart", action="store_true",
                     help="use the streaming RGB/YCbCr approximation in chart mode")
    cli.add_argument("--native-chart", action="store_true",
                     help="for chart mode, emit the native RGB colors before the JPEG preview adjustment")
    cli.add_argument("--compare-jpeg", action="store_true",
                     help="also compare the JPEG-encoded RTL capture to the supplied JPEG, including exact bytes")
    cli.add_argument("--results", type=Path, default=ROOT / "results")
    cli.add_argument("--sim", choices=("auto", "verilator", "questa"), default="auto")
    cli.add_argument("--profile", choices=("reference-set", *PROFILES), default="reference-set",
                     help="reference-set assigns PIC1=low-key, PIC11/PIC12=chart and all others=portrait")
    cli.add_argument("--seed", type=int, default=401, help="deterministic AXI bubbles/backpressure seed")
    timing = cli.add_mutually_exclusive_group()
    timing.add_argument("--no-stalls", action="store_true", help="continuous input VALID and output READY")
    timing.add_argument("--check-stalls", action="store_true",
                        help="run twice and require pixel-identical stalled and unstalled captures")
    cli.add_argument("--require-exact", action="store_true", help="return exit code 2 if any RGB pixel differs")
    args = cli.parse_args()
    if args.source and (args.pic or args.all or args.images):
        cli.error("a single source path cannot be combined with --pic, --all or --images")
    local_images = ROOT / "images"
    shared_images = ROOT.parent / "Filter_Num_1" / "images"
    if args.images is None:
        args.images = shared_images if not local_images.is_dir() and shared_images.is_dir() else local_images
    if args.all:
        args.pic = list(range(1, 13))
    elif args.pic is None:
        args.pic = [1]
    if len(set(args.pic)) != len(args.pic) or min(args.pic) < 1:
        cli.error("use distinct positive picture numbers")
    if args.references is None and args.source is None and max(args.pic) <= 12:
        if args.images.resolve() in (local_images.resolve(), shared_images.resolve()):
            bundled = ROOT / "reference"
            if bundled.is_dir():
                args.references = bundled
    if (args.require_exact or args.compare_jpeg) and args.references is None:
        cli.error("--require-exact and --compare-jpeg need bundled references or an explicit --references path")
    if not -2147483648 <= args.seed <= 2147483647:
        cli.error("--seed must be a signed 32-bit integer")
    return args


def select_simulator(choice):
    required = {"questa": ("vsim", "vlog", "vlib", "vmap"), "verilator": ("verilator",)}
    preferred = ("questa", "verilator") if os.name == "nt" else ("verilator", "questa")
    missing_tools = []
    for simulator in preferred if choice == "auto" else (choice,):
        missing = [tool for tool in required[simulator] if not shutil.which(tool)]
        if not missing:
            return simulator
        missing_tools.append(f"{simulator}: {', '.join(missing)}")
    raise ValueError("Missing simulator commands on PATH (" + "; ".join(missing_tools) + "). "
                     "For Questa, run from its command prompt or add its executable directory to PATH. "
                     "Verilator 5 requires GNU Make and a C++20 compiler.")


def build(simulator, width, height, native_chart=False, fast_chart=False, run_id=None, texture_aware=False, reconstruct=True):
    variant = f"{width}x{height}" + ("_native_chart" if native_chart else "")
    variant += "_fast_chart" if fast_chart else ""
    variant += "_texture" if texture_aware else ""
    variant += "_reconstruct" if reconstruct else ""
    match_preview = int(not native_chart)
    jpeg_blocks = int(not fast_chart)
    build_dir = ROOT / "build" / simulator / variant
    if run_id is not None:
        build_dir = build_dir / run_id
    build_dir.mkdir(parents=True, exist_ok=True)
    rtl = ROOT / "rtl"
    sources = sorted(rtl.glob("*.sv"), key=lambda p: (not p.stem.endswith("_pkg"), p.name))
    if not sources:
        raise ValueError(f"No RTL source files in {rtl}")
    sources.append(ROOT / "tb" / f"{TOP}.sv")
    if simulator == "verilator":
        subprocess.run(["verilator", "--binary", "--timing", "--assert", "-j", "2", "-CFLAGS", "-std=c++20",
                        "-Wno-TIMESCALEMOD", "--top-module", TOP, "--Mdir", build_dir,
                        f"-GFRAME_WIDTH={width}", f"-GFRAME_HEIGHT={height}",
                        f"-GMATCH_PREVIEW_RGB={match_preview}", f"-GJPEG_BLOCKS={jpeg_blocks}", f"-GTEXTURE_AWARE={int(texture_aware)}", f"-GPORTRAIT_RECONSTRUCT={int(reconstruct)}", f"-I{rtl}", f"-I{ROOT / 'tb'}",
                        *sources], cwd=ROOT, check=True)
        executable = build_dir / ("V" + TOP + (".exe" if os.name == "nt" else ""))
        return [executable], ROOT

    # Keep compiler artifacts and project mappings private to this filter's build directory.
    work = build_dir / "work"
    if not (build_dir / "modelsim.ini").exists():
        subprocess.run(["vmap", "-c"], cwd=build_dir, check=True)
    if not work.is_dir():
        subprocess.run(["vlib", "work"], cwd=build_dir, check=True)
    subprocess.run(["vmap", "work", work], cwd=build_dir, check=True)
    subprocess.run(["vlog", "-sv", "-work", "work", f"+incdir+{rtl}", f"+incdir+{ROOT / 'tb'}", *sources],
                   cwd=build_dir, check=True)
    # vsim runs from ROOT so the HDL can load rtl/*.mem. Keep the Tcl-facing
    # paths relative with forward slashes, including on Windows.
    sim_dir = build_dir.relative_to(ROOT).as_posix()
    return (["vsim", "-c", "-modelsimini", f"{sim_dir}/modelsim.ini", "-onfinish", "exit",
             "-l", f"{sim_dir}/transcript.log", "-wlf", f"{sim_dir}/vsim.wlf",
             f"-gFRAME_WIDTH={width}", f"-gFRAME_HEIGHT={height}",
             f"-gMATCH_PREVIEW_RGB={match_preview}", f"-gJPEG_BLOCKS={jpeg_blocks}", f"-gTEXTURE_AWARE={int(texture_aware)}", f"-gPORTRAIT_RECONSTRUCT={int(reconstruct)}", "work." + TOP], ROOT)


def indexed_inputs(directory, picture_numbers):
    if not directory.is_dir():
        raise ValueError(f"Missing input JPEG directory: {directory.resolve()}. "
                         "Restore the images folder or pass --images PATH to the original PIC JPEGs.")
    images = defaultdict(list)
    for path in directory.iterdir():
        if path.is_file() and path.suffix.lower() in (".jpg", ".jpeg"):
            images[path.stem.lower()].append(path)
    selected = []
    for n in picture_numbers:
        matches = images[f"pic{n}"]
        if len(matches) != 1:
            raise ValueError(f"Expected one PIC{n} JPEG in {directory}, found {len(matches)}")
        selected.append((f"PIC{n}", matches[0]))
    return selected


def reference_bytes(path, name):
    if path.is_dir():
        return (path / name).read_bytes()
    with zipfile.ZipFile(path) as archive:
        matches = [p for p in archive.namelist() if Path(p).name.lower() == name.lower()]
        if len(matches) != 1:
            raise ValueError(f"Expected one {name} in {path}, found {len(matches)}")
        return archive.read(matches[0])


def simulate(command, cwd, name, original, profile, seed, no_stalls, trace_dir=None):
    # No references are opened or passed to the simulator. Relative plusargs allow
    # checkout paths containing spaces, including in commercial simulators.
    temp_parent = ROOT / "build"
    with tempfile.TemporaryDirectory(dir=temp_parent, prefix="frame_") as temporary:
        frame_dir = Path(temporary)
        stimulus, capture = frame_dir / "input.rgb", frame_dir / "output.rgb"
        rgb = original.convert("RGB")
        width, height = rgb.size
        stimulus.write_bytes(rgb.tobytes())
        flags = [f"+INPUT={stimulus.relative_to(cwd).as_posix()}",
                 f"+OUTPUT={capture.relative_to(cwd).as_posix()}",
                 f"+WIDTH={width}", f"+HEIGHT={height}",
                 f"+PROFILE={PROFILES[profile]}", f"+SEED={seed}"]
        if trace_dir is not None:
            trace_dir.mkdir(parents=True, exist_ok=False)
            flags.append(f"+TRACE_DIR={trace_dir.relative_to(cwd).as_posix()}")
        if no_stalls:
            flags.append("+NO_STALLS")
        print(f"{name}  {width}x{height}  profile={profile}  stalls={not no_stalls}", flush=True)
        cmd = [*command, *flags]
        if command[0] == "vsim":
            # Separate log and waveform per picture; run the real Tcl macro.
            for option, suffix in (("-l", "transcript.log"), ("-wlf", "vsim.wlf")):
                i = cmd.index(option) + 1
                path = Path(cmd[i])
                cmd[i] = (path.parent / f"{name}_{suffix}").as_posix()
            cmd.extend(["-do", "do sim/run.do"])
        error_line = re.compile(r"^\s*(?:#\s*)?(?:\*\*\s+(?:error|fatal):|%error)", re.I)
        frame_pass = re.compile(rf"^(?:#\s*)?RTL PASS\s+{width}x{height}\s+input={width*height} output={width*height}\b")
        had_error = frame_complete = False
        with subprocess.Popen(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors="replace") as process:
            for line in process.stdout:
                print(line, end="", flush=True)
                had_error |= bool(error_line.match(line))
                frame_complete |= bool(frame_pass.match(line))
            status = process.wait()
        if status:
            raise subprocess.CalledProcessError(status, cmd)
        if had_error:
            raise RuntimeError(f"{name}: simulator reported an RTL error")
        if not frame_complete:
            raise RuntimeError(f"{name}: simulator stopped without a complete checked frame")
        raw = capture.read_bytes()
        if len(raw) != 3 * width * height:
            raise RuntimeError(f"{name}: received {len(raw)} RGB bytes for {width}x{height}")
        return Image.frombytes("RGB", (width, height), raw)


def save_capture(output, path):
    # Replace a previous result only after a complete, checked capture is available.
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, suffix=".bmp") as saved:
        tmp_name = saved.name
    try:
        output.save(tmp_name, "BMP")
        os.replace(tmp_name, path)
    finally:
        Path(tmp_name).unlink(missing_ok=True)


def compare(output, reference):
    with Image.open(io.BytesIO(reference)) as im:
        if im.size != output.size:
            raise ValueError(f"Reference dimensions {im.size} differ from RTL capture {output.size}")
        ref = np.asarray(im.convert("RGB"), dtype=np.int16)
    diff = np.asarray(output, dtype=np.int16) - ref
    return {
        "pixels": output.width * output.height,
        "exact_pixels": int(np.count_nonzero(np.all(diff == 0, axis=2))),
        "sum_abs": int(np.abs(diff).sum(dtype=np.int64)),
        "sum_sq": int(np.square(diff, dtype=np.int32).sum(dtype=np.int64)),
        "max_abs": int(np.max(np.abs(diff))),
    }


def compare_jpeg(output, reference):
    """Encode only captured pixels. Reference headers supply publicly stored encoder settings."""
    with Image.open(io.BytesIO(reference)) as ref:
        if ref.format != "JPEG" or ref.mode != "RGB":
            raise ValueError("JPEG comparison requires a three-component RGB reference JPEG")
        sampling = JpegImagePlugin.get_sampling(ref)
        if sampling not in (0, 1, 2):
            raise ValueError(f"Unsupported reference JPEG sampling layout {ref.layer}")
        progressive = bool(ref.info.get("progressive") or ref.info.get("progression"))
        encoded = io.BytesIO()
        output.save(encoded, format="JPEG", qtables=ref.quantization, subsampling=sampling,
                    progressive=progressive, optimize=True, icc_profile=ref.info.get("icc_profile"))
    payload = encoded.getvalue()
    with Image.open(io.BytesIO(payload)) as decoded:
        counts = compare(decoded.convert("RGB"), reference)
    settings = {
        "jpeg_sampling": ("4:4:4", "4:2:2", "4:2:0")[sampling],
        "progressive": progressive, "encoded_bytes": len(payload), "reference_bytes": len(reference),
        "file_bytes_identical": payload == reference,
    }
    return counts, settings


def accumulate(totals, counts):
    for key in totals:
        if key == "max_abs":
            totals[key] = max(totals[key], counts[key])
        else:
            totals[key] += counts[key]


def metrics(picture, profile, counts):
    pixels = counts["pixels"]
    mse = counts["sum_sq"] / (3 * pixels)
    return {
        "picture": picture, "profile": profile, "pixels": pixels,
        "exact_pixels": counts["exact_pixels"], "different_pixels": pixels - counts["exact_pixels"],
        "exact_percent": f"{100 * counts['exact_pixels'] / pixels:.6f}",
        "rgb8_mae": f"{counts['sum_abs'] / (3 * pixels):.6f}", "rgb8_rmse": f"{math.sqrt(mse):.6f}",
        "psnr_db": f"{10 * math.log10(255**2 / mse):.6f}" if mse else "inf",
        "max_channel_error": counts["max_abs"],
    }


def write_csv(rows, out):
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", newline="", dir=out.parent,
                                     delete=False, suffix=".csv") as stream:
        tmp_name = stream.name
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    try:
        os.replace(tmp_name, out)
    finally:
        Path(tmp_name).unlink(missing_ok=True)


def main():
    args = get_args()
    selected = [(args.source.stem, args.source)] if args.source else indexed_inputs(args.images, args.pic)
    if args.source:
        print(f"Input image: {args.source.resolve()}", flush=True)
    else:
        print(f"Input JPEGs ({len(selected)}): {args.images.resolve()}", flush=True)
    print(f"Output directory: {args.results.resolve()}", flush=True)
    simulator = select_simulator(args.sim)
    print(f"RTL simulator: {simulator}", flush=True)
    args.results.mkdir(parents=True, exist_ok=True)
    builds, rows = {}, []
    totals = dict.fromkeys(("pixels", "exact_pixels", "sum_abs", "sum_sq", "max_abs"), 0)
    jpeg_rows = []
    jpeg_totals = totals.copy()
    for name, source in selected:
        profile = args.profile
        if profile == "reference-set":
            profile = {"pic1": "low-key", "pic11": "chart", "pic12": "chart"}.get(name.lower(), "portrait")
        report_profile = "chart-native" if args.native_chart and profile == "chart" else profile
        with Image.open(source) as original:
            if not (1 <= original.width <= 3840 and 1 <= original.height <= 2160):
                raise ValueError(f"Testbench supports 1..3840 by 1..2160, got {original.size} for {source}")
            if original.size not in builds:
                builds[original.size] = build(simulator, *original.size, native_chart=args.native_chart,
                                              fast_chart=args.fast_chart)
            driver = (*builds[original.size], name, original, profile, args.seed)
            output = simulate(*driver, args.no_stalls)
            if args.check_stalls:
                continuous = simulate(*driver, True)
                if continuous.tobytes() != output.tobytes():
                    raise RuntimeError(f"{name}: AXI stalls changed the pixel values")
                print(f"{name}: stalled and continuous-stream captures match exactly")
            save_capture(output, args.results / f"{name}_filtered.bmp")
        if args.references:
            reference = reference_bytes(args.references, f"{name}_filtered.jpg")
            counts = compare(output, reference)
            accumulate(totals, counts)
            row = metrics(name, report_profile, counts)
            rows.append(row)
            print(f"{name}: {row['exact_pixels']}/{row['pixels']} RGB pixels exact "
                  f"({row['exact_percent']}%), MAE {row['rgb8_mae']}, PSNR {row['psnr_db']} dB")
            if args.compare_jpeg:
                encoded_counts, settings = compare_jpeg(output, reference)
                accumulate(jpeg_totals, encoded_counts)
                encoded_row = {**metrics(name, report_profile, encoded_counts), **settings}
                jpeg_rows.append(encoded_row)
                print(f"{name} after JPEG encoding: {encoded_row['exact_pixels']}/{encoded_row['pixels']} "
                      f"RGB pixels exact, file bytes identical={settings['file_bytes_identical']}")
    if jpeg_rows:
        summary = {
            **metrics("ALL", "", jpeg_totals), "jpeg_sampling": "", "progressive": "",
            "encoded_bytes": sum(row["encoded_bytes"] for row in jpeg_rows),
            "reference_bytes": sum(row["reference_bytes"] for row in jpeg_rows),
            "file_bytes_identical": all(row["file_bytes_identical"] for row in jpeg_rows),
        }
        print(f"JPEG comparison: {sum(row['file_bytes_identical'] for row in jpeg_rows)}/{len(jpeg_rows)} "
              f"files byte-identical. Report: jpeg_comparison.csv")
        write_csv([*jpeg_rows, summary], args.results / "jpeg_comparison.csv")
    if rows:
        aggregate = metrics("ALL", "", totals)
        rows.append(aggregate)
        filename = "comparison.csv" if args.all else "_".join(name for name, _ in selected) + "_comparison.csv"
        write_csv(rows, args.results / filename)
        print(f"Reference comparison: {aggregate['different_pixels']:,} different pixels out of "
              f"{totals['pixels']:,}. Report: {filename}")
        if args.require_exact and aggregate["different_pixels"]:
            return 2
    return 0


if __name__ == "__main__":
    from sim.run_images import main
    sys.exit(main())
