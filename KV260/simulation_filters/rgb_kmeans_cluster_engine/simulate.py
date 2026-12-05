"""Run the supplied RGB clustering RTL on one or all of the twelve photos."""

import argparse
from datetime import datetime
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parent
TOP = "tb_rgb_kmeans_cluster_engine"


def resolve_image(request, directory):
    path = Path(request)
    stem = path.stem.upper()
    if stem.isdigit():
        stem = "PIC" + stem
    if not re.fullmatch(r"PIC(?:[1-9]|1[0-2])", stem):
        raise ValueError(f"Select PIC1 through PIC12; got {request!r}")
    if path.is_file():
        return stem, path.resolve()

    # Accept Filter_Num_1's run.cmd convention, e.g. images/PIC1.JPG.
    if path.parent != Path(".") and path.parent != Path("images"):
        raise FileNotFoundError(path)
    if path.suffix.lower() not in ("", ".jpg", ".jpeg"):
        raise ValueError(f"Expected a JPEG input, got {request!r}")
    for photo in directory.iterdir():
        if photo.stem.upper() == stem and photo.suffix.lower() in (".jpg", ".jpeg"):
            return stem, photo
    raise FileNotFoundError(f"No {stem} JPEG in {directory}")


def simulator_tools(choice):
    programs = {"questa": ("vsim", "vlib", "vcom"), "nvc": ("nvc",), "ghdl": ("ghdl",)}
    for name in (programs if choice == "auto" else [choice]):
        executables = {tool: shutil.which(tool) for tool in programs[name]}
        # Common installation used by the KV260 Windows simulations.
        if name == "questa" and not all(executables.values()) and sys.platform == "win32":
            folder = Path(r"C:\questasim64_2024.1\win64")
            executables = {tool: shutil.which(tool, path=str(folder)) for tool in programs[name]}
        if all(executables.values()):
            return name, executables
    raise RuntimeError(f"No usable {choice if choice != 'auto' else 'VHDL'} simulator. "
                       "Add Questa (vsim, vlib, vcom), NVC or GHDL to PATH.")


def say(message, log):
    print(message, flush=True)
    print(message, file=log, flush=True)


def run(command, work, log, require_pass=False):
    say("$ " + subprocess.list2cmdline([str(arg) for arg in command]), log)
    passed = False
    with subprocess.Popen(command, cwd=work, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, errors="replace") as process:
        for line in process.stdout:
            say(line.rstrip("\n"), log)
            if "RTL_FRAME_PASS" in line:
                passed = True
        status = process.wait()
    if status:
        raise RuntimeError(f"{Path(command[0]).name} exited with code {status}")
    if require_pass and not passed:
        raise RuntimeError("Simulation ended without the testbench's RTL_FRAME_PASS report")


def compile_design(name, tools, work, log):
    manifest = ROOT / "sim" / "files.f"
    sources = [ROOT / line.strip() for line in manifest.read_text(encoding="utf-8").splitlines() if line.strip()]
    if name == "questa":
        run([tools["vlib"], "work"], work, log)
        run([tools["vcom"], "-2008", "-work", "work", *sources], work, log)
    elif name == "nvc":
        run([tools["nvc"], "--std=2008", "-a", *sources], work, log)
    else:
        run([tools["ghdl"], "-a", "--std=08", *sources], work, log)


def simulate(name, tools, size, work, log):
    settings = [f"G_WIDTH={size[0]}", f"G_HEIGHT={size[1]}", "G_INPUT_FILE=input.rgb",
                "G_OUTPUT_FILE=output.rgb", "G_PALETTE_FILE=palette.hex"]
    if name == "questa":
        control = ("onerror {quit -code 1}; onbreak {quit -code 1}; "
                   "set BreakOnAssertion 2; run -all; quit -code 0")
        command = [tools["vsim"], "-c", "-onfinish", "exit",
                   *["-g" + setting for setting in settings], "work." + TOP, "-do", control]
    elif name == "nvc":
        command = [tools["nvc"], "--std=2008", "--ieee-warnings=off-at-0", "-e"]
        for setting in settings:
            command.extend(["-g", setting])
        command.extend([TOP, "-r", "--exit-severity=error", TOP])
    else:
        command = [tools["ghdl"], "-r", "--std=08", TOP,
                   *["-g" + setting for setting in settings], "--assert-level=error",
                   "--ieee-asserts=disable-at-0"]
    run(command, work, log, require_pass=True)


def process_image(stem, path, max_width, simulator, tools, work, results, log, Image):
    palette = ROOT / "palettes" / (stem + ".hex")
    shutil.copyfile(palette, work / "palette.hex")
    with Image.open(path) as source:
        frame = source.convert("RGB")
    if max_width and frame.width > max_width:
        height = max(1, round(frame.height * max_width / frame.width))
        frame = frame.resize((max_width, height), Image.Resampling.LANCZOS)
    size = frame.size
    (work / "input.rgb").write_bytes(frame.tobytes())
    frame.close()
    raw = work / "output.rgb"
    raw.unlink(missing_ok=True)
    say(f"{path.name}: {size[0]} x {size[1]}, palette {palette.name}", log)
    simulate(simulator, tools, size, work, log)
    data = raw.read_bytes()
    expected = size[0] * size[1] * 3
    if len(data) != expected:
        raise ValueError(f"{stem} capture has {len(data)} bytes, expected {expected}")
    output = results / (stem + "_filtered.bmp")
    # Publish only a complete checked frame, even if a rerun is interrupted.
    with tempfile.NamedTemporaryFile(dir=results, suffix=".bmp", delete=False) as tmp:
        pending = Path(tmp.name)
    try:
        with Image.frombytes("RGB", size, data) as image:
            image.save(pending, format="BMP")
        pending.replace(output)
    finally:
        pending.unlink(missing_ok=True)
    say(f"Wrote {output}", log)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("photo", nargs="?", help="PIC1..PIC12 or an input JPEG path")
    selection.add_argument("--image", help="one image name or path (default PIC1)")
    selection.add_argument("--all", action="store_true", help="run PIC1 through PIC12")
    parser.add_argument("--images-dir", type=Path, help="directory containing the twelve JPEGs")
    parser.add_argument("--simulator", choices=("auto", "questa", "nvc", "ghdl"), default="auto")
    parser.add_argument("--max-width", type=int, help="resize only for a smaller preview run")
    args = parser.parse_args()
    if args.max_width is not None and args.max_width < 1:
        parser.error("--max-width must be positive")
    directory = args.images_dir
    if directory is None:
        candidates = (ROOT / "images", ROOT.parent / "Filter_Num_20" / "images",
                      ROOT.parent / "Filter_Num_1" / "images")
        directory = next((p for p in candidates if p.is_dir()), candidates[0])
    results = ROOT / "results"
    if args.max_width:
        results /= f"preview_{args.max_width}"
    logs = results / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    log_path = logs / (datetime.now().strftime("run_%Y%m%d_%H%M%S_%f") + ".log")
    with log_path.open("w", encoding="utf-8") as log:
        say(f"Simulation log: {log_path}", log)
        try:
            try:
                from PIL import Image
            except ImportError as exc:
                raise RuntimeError("Install Pillow with: python -m pip install Pillow") from exc
            requests = [f"PIC{i}" for i in range(1, 13)] if args.all else [args.image or args.photo or "PIC1"]
            photos = [resolve_image(request, directory) for request in requests]
            simulator, tools = simulator_tools(args.simulator)
            with tempfile.TemporaryDirectory(prefix="rgb_kmeans_") as tmp:
                work = Path(tmp)
                say(f"Compiling for {simulator}...", log)
                compile_design(simulator, tools, work, log)
                for count, (stem, path) in enumerate(photos, 1):
                    say(f"[{count}/{len(photos)}] Simulating {stem}", log)
                    process_image(stem, path, args.max_width, simulator, tools, work, results, log, Image)
            say(f"Completed {len(photos)} image(s).", log)
        except (OSError, ValueError, RuntimeError) as exc:
            say(f"ERROR: {exc}", log)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
