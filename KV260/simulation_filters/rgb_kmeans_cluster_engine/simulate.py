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
MATTE_DIR = ROOT / "rtl" / "matte"
MATTE_ROMS = ("matte_class_map.hex", "matte_palette.hex")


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


def simulator_tools(choice, balance_only=False):
    programs = {"questa": ("vsim", "vlib", "vcom", "vlog"),
                "nvc": ("nvc", "verilator"), "ghdl": ("ghdl", "verilator")}
    if balance_only:
        programs = {"questa": ("vsim", "vlib", "vlog"), "verilator": ("verilator",)}
        if choice in ("ghdl", "nvc"):
            choice = "verilator"  # Same SV backend used for their preprocessing pass.
    for name in (programs if choice == "auto" else [choice]):
        executables = {tool: shutil.which(tool) for tool in programs[name]}
        # Common installation used by the KV260 Windows simulations.
        if name == "questa" and not all(executables.values()) and sys.platform == "win32":
            folder = Path(r"C:\questasim64_2024.1\win64")
            executables = {tool: shutil.which(tool, path=str(folder)) for tool in programs[name]}
        if all(executables.values()):
            return name, executables
    if balance_only:
        raise RuntimeError("Image-balance simulation requires Questa (vsim, vlib, vlog) or Verilator.")
    raise RuntimeError(f"No usable {choice if choice != 'auto' else 'VHDL'} simulator. "
                       "Add mixed-language Questa (vsim, vlib, vcom, vlog) or NVC/GHDL plus Verilator to PATH.")


def say(message, log):
    print(message, flush=True)
    print(message, file=log, flush=True)


def run(command, work, log, pass_marker=None):
    say("$ " + subprocess.list2cmdline([str(arg) for arg in command]), log)
    passed = False
    with subprocess.Popen(command, cwd=work, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, errors="replace") as process:
        for line in process.stdout:
            say(line.rstrip("\n"), log)
            if pass_marker and pass_marker in line:
                passed = True
        status = process.wait()
    if status:
        raise RuntimeError(f"{Path(command[0]).name} exited with code {status}")
    if pass_marker and not passed:
        raise RuntimeError(f"Simulation ended without the testbench's {pass_marker} report")


def sources(suffix):
    manifest = ROOT / "sim" / "files.f"
    return [ROOT / line.strip() for line in manifest.read_text(encoding="utf-8").splitlines()
            if line.strip().endswith(suffix)]


def compile_design(name, tools, work, log, balance_only=False):
    for rom in ("gamma_cartoon.hex", "reference_balance.hex", "regional_balance.hex"):
        shutil.copyfile(ROOT / "rtl" / "image_balance" / rom, work / rom)
    if balance_only:
        if name == "questa":
            run([tools["vlib"], "work"], work, log)
            run([tools["vlog"], "-sv", "-work", "work", *sources(".sv"),
                 ROOT / "tb" / "preprocess_raw.sv"], work, log)
        return
    vhdl = sources(".vhd")
    if name == "questa":
        run([tools["vlib"], "work"], work, log)
        run([tools["vlog"], "-sv", "-work", "work", *sources(".sv")], work, log)
        run([tools["vcom"], "-2008", "-work", "work", *vhdl], work, log)
    elif name == "nvc":
        run([tools["nvc"], "--std=2008", "-a", *vhdl], work, log)
    else:
        run([tools["ghdl"], "-a", "--std=08", *vhdl], work, log)


def preprocess_verilator(tools, size, frames, work, log, preserve_camera_gain=False, matte_six=False):
    # Compile once per geometry and camera profile.
    width, height = size
    build = work / f"preprocess_{width}x{height}_gain{int(preserve_camera_gain)}_matte{int(matte_six)}"
    binary = build / ("Vpreprocess_raw.exe" if sys.platform == "win32" else "Vpreprocess_raw")
    if not binary.is_file():
        run([tools["verilator"], "--binary", "--timing", "-Wno-fatal", "--Mdir", build,
             "--top-module", "preprocess_raw", f"-GFRAME_WIDTH={width}", f"-GFRAME_HEIGHT={height}",
             f"-GPRESERVE_CAMERA_GAIN={int(preserve_camera_gain)}", f"-GMATTE_SIX={int(matte_six)}",
             *sources(".sv"), ROOT / "tb" / "preprocess_raw.sv"], work, log)
    out = work / "rtl_corrected.rgb"
    out.unlink(missing_ok=True)
    run([binary, f"+FRAMES={frames}", "+INPUT=input.rgb", "+OUTPUT=rtl_corrected.rgb"],
        work, log, pass_marker="PREPROCESS_FRAME_PASS")
    if out.stat().st_size != width * height * 3:
        raise ValueError("Truncated preprocessor output")


def simulate(name, tools, size, frames, work, log, save_image_balance, preserve_camera_gain=False, matte_six=False):
    replay = name != "questa"
    if replay:
        preprocess_verilator(tools, size, frames, work, log, preserve_camera_gain, matte_six)
    input_name = "input.rgb"
    balance_output = "image_balance.rgb"
    if replay:
        input_name = "rtl_matte.rgb" if matte_six else "rtl_corrected.rgb"
    if replay and matte_six:
        # The VHDL stage-0 monitor sees the replayed classifier input. Save the
        # actual SV balance tap separately, after checking it against its model.
        balance_output = "replay_tap.rgb"
        (work / balance_output).unlink(missing_ok=True)
        if (work / "rtl_corrected.rgb").read_bytes() != (work / "corrected.rgb").read_bytes():
            raise ValueError("SV image balance differs from its reference")
    settings = [f"G_WIDTH={size[0]}", f"G_HEIGHT={size[1]}", f"G_INPUT_FILE={input_name}",
                "G_OUTPUT_FILE=output.rgb", "G_PALETTE_FILE=palette.hex",
                "G_REFERENCE_FILE=corrected.rgb", f"G_BALANCE_OUTPUT_FILE={balance_output}",
                f"G_PRESERVE_CAMERA_GAIN={int(preserve_camera_gain)}",
                f"G_MATTE_SIX={str(matte_six).lower()}"]
    if save_image_balance is not None:
        settings.append(f"G_SAVE_IMAGE_BALANCE={str(save_image_balance).lower()}")
    if replay:
        settings.extend(["G_PREPROCESSED_INPUT=true", "G_FRAMES=1"])
    else:
        settings.append(f"G_FRAMES={frames}")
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
    run(command, work, log, pass_marker="RTL_FRAME_PASS")
    if replay and matte_six and (work / balance_output).is_file():
        shutil.copyfile(work / "rtl_corrected.rgb", work / "image_balance.rgb")


def process_image(stem, path, max_width, simulator, tools, work, results, log, Image, save_image_balance, balance_only=False, resolution=None, balance_profile="fixture", matte_six=False):
    from tools.precluster_model import camera_gain_capture, corrected_frame, FRAMES
    import numpy as np

    with Image.open(path) as source:
        frame = source.convert("RGB")
    if resolution and frame.size != resolution:
        frame = frame.resize(resolution, Image.Resampling.LANCZOS)
    elif max_width and frame.width > max_width:
        height = max(1, round(frame.height * max_width / frame.width))
        frame = frame.resize((max_width, height), Image.Resampling.LANCZOS)
    size = frame.size
    (work / "input.rgb").write_bytes(frame.tobytes())
    preserve_camera_gain = camera_gain_capture(stem) if balance_profile == "fixture" else balance_profile == "camera"
    say(f"{stem} balance profile: {'camera gain' if preserve_camera_gain else 'adaptive'}", log)
    corrected = corrected_frame(np.asarray(frame), preserve_camera_gain=preserve_camera_gain)
    reference = corrected.tobytes()
    frame.close()
    if balance_only:
        say(f"{path.name}: {size[0]} x {size[1]}, image balance only", log)
        raw = work / "rtl_corrected.rgb"
        raw.unlink(missing_ok=True)
        if simulator == "questa":
            run([tools["vsim"], "-c", "-onfinish", "exit", f"-gFRAME_WIDTH={size[0]}",
                 f"-gFRAME_HEIGHT={size[1]}", f"-gPRESERVE_CAMERA_GAIN={int(preserve_camera_gain)}", "work.preprocess_raw", f"+FRAMES={FRAMES}",
                 "-do", "onerror {quit -code 1}; run -all; quit -code 0"],
                work, log, pass_marker="PREPROCESS_FRAME_PASS")
        else:
            preprocess_verilator(tools, size, FRAMES, work, log, preserve_camera_gain)
        if raw.read_bytes() != reference:
            raise ValueError(f"{stem} image-balance output differs from the reference")
        captures = [(raw, stem + "_image_balance.bmp")]
    else:
        if matte_six:
            from tools.matte_model import matte_frame
            palette = MATTE_DIR / "matte_palette.hex"
            for rom in MATTE_ROMS:
                shutil.copyfile(MATTE_DIR / rom, work / rom)
            (work / "matte.rgb").write_bytes(matte_frame(corrected).tobytes())
        else:
            palette = ROOT / "palettes" / (stem + ".hex")
        shutil.copyfile(palette, work / "palette.hex")
        (work / "corrected.rgb").write_bytes(reference)
        clustered = work / "output.rgb"
        balanced = work / "image_balance.rgb"
        for capture in (clustered, balanced):
            capture.unlink(missing_ok=True)
        say(f"{path.name}: {size[0]} x {size[1]}, palette {palette.name}", log)
        simulate(simulator, tools, size, FRAMES, work, log, save_image_balance, preserve_camera_gain, matte_six)

        captures = [(clustered, stem + "_filtered.bmp")]
        # With no command-line override, the VHDL generic controls capture.
        if save_image_balance is True or (save_image_balance is None and balanced.exists()):
            captures.append((balanced, stem + "_image_balance.bmp"))

    expected = size[0] * size[1] * 3
    with tempfile.TemporaryDirectory(dir=results) as pending:
        for raw, filename in captures:
            data = raw.read_bytes()
            if len(data) != expected:
                raise ValueError(f"{raw.name} has {len(data)} bytes, expected {expected}")
            with Image.frombytes("RGB", size, data) as image:
                image.save(Path(pending) / filename, format="BMP")
        for _, filename in captures:
            output = results / filename
            (Path(pending) / filename).replace(output)
            say(f"Wrote {output}", log)


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("photo", nargs="?", help="PIC1..PIC12 or an input JPEG path")
    selection.add_argument("--image", help="one image name or path (default PIC1)")
    selection.add_argument("--all", action="store_true", help="run PIC1 through PIC12")
    parser.add_argument("--images-dir", type=Path, help="directory containing the twelve JPEGs")
    parser.add_argument("--simulator", choices=("auto", "questa", "nvc", "ghdl"), default="auto")
    geometry = parser.add_mutually_exclusive_group()
    for width, height in ((960, 540), (1920, 1080), (2048, 1152)):
        geometry.add_argument(f"--{width}x{height}", dest="resolution", action="store_const",
                              const=(width, height), help=f"simulate at exactly {width} x {height}")
    geometry.add_argument("--max-width", type=int, help="resize only for a smaller preview run")
    parser.add_argument("--balance-profile", choices=("fixture", "camera", "adaptive"), default="fixture",
                        help="use the supplied photo's capture profile or override it for this run")
    parser.add_argument("--matte-six", action="store_true",
                        help="apply the fixed six-skin-tone matte profile before clustering")
    parser.add_argument("--no-clustering", action="store_true",
                        help="simulate only rgb_image_balance and write its BMP")
    balance = parser.add_mutually_exclusive_group()
    balance.add_argument("--image-balance", dest="save_image_balance", action="store_true",
                         help="save the corrected frame alongside the clustered BMP")
    balance.add_argument("--no-image-balance", dest="save_image_balance", action="store_false",
                         help="save only the clustered BMP")
    parser.set_defaults(save_image_balance=None)
    args = parser.parse_args()
    if args.matte_six and args.no_clustering:
        parser.error("--matte-six requires clustering")
    if args.matte_six:
        missing = [name for name in MATTE_ROMS if not (MATTE_DIR / name).is_file()]
        if missing:
            parser.error("Missing " + ", ".join(missing) + ". Extract the private six-tone profile ZIP "
                         "in the rgb_kmeans_cluster_engine project folder; both HEX files belong in rtl/matte/.")
    if args.no_clustering and args.save_image_balance is False:
        parser.error("--no-clustering and --no-image-balance disable both outputs")
    if args.max_width is not None and args.max_width < 1:
        parser.error("--max-width must be positive")
    directory = args.images_dir
    if directory is None:
        candidates = (ROOT / "images", ROOT.parent / "Filter_Num_20" / "images",
                      ROOT.parent / "Filter_Num_1" / "images")
        directory = next((p for p in candidates if p.is_dir()), candidates[0])
    results = ROOT / "results"
    if args.resolution:
        width, height = args.resolution
        results /= f"{width}x{height}"
    elif args.max_width:
        results /= f"preview_{args.max_width}"
    if args.matte_six:
        results /= "matte_six"
    logs = results / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    log_path = logs / (datetime.now().strftime("run_%Y%m%d_%H%M%S_%f") + ".log")
    with log_path.open("w", encoding="utf-8") as log:
        say(f"Simulation log: {log_path}", log)
        try:
            try:
                from PIL import Image
                import numpy
            except ImportError as exc:
                raise RuntimeError("Install dependencies with: python -m pip install Pillow numpy") from exc
            requests = [f"PIC{i}" for i in range(1, 13)] if args.all else [args.image or args.photo or "PIC1"]
            photos = [resolve_image(request, directory) for request in requests]
            simulator, tools = simulator_tools(args.simulator, args.no_clustering)
            with tempfile.TemporaryDirectory(prefix="rgb_kmeans_") as tmp:
                work = Path(tmp)
                say(f"Compiling for {simulator}...", log)
                compile_design(simulator, tools, work, log, args.no_clustering)
                for count, (stem, path) in enumerate(photos, 1):
                    say(f"[{count}/{len(photos)}] Simulating {stem}", log)
                    process_image(stem, path, args.max_width, simulator, tools, work, results, log,
                                  Image, args.save_image_balance, args.no_clustering, args.resolution, args.balance_profile, args.matte_six)
            say(f"Completed {len(photos)} image(s).", log)
        except (OSError, ValueError, RuntimeError) as exc:
            say(f"ERROR: {exc}", log)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
