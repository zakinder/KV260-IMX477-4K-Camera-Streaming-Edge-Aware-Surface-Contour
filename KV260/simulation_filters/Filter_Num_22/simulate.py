"""Run the supplied RGB clustering RTL on one or all of the twelve photos."""

import argparse
from datetime import datetime
import hashlib
import json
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


def surface_roms(mode):
    if mode in (2, 3):
        if mode == 3:
            from tools.surface_detail import DEPTH, rom_name
        else:
            from tools.surface_bands import DEPTH, rom_name
        return tuple(rom_name(level) for level in range(DEPTH+1))
    return ("matte_surface.hex",) if mode else ()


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


def calibrated_eye_geometry(image_path, size, profile_dir=MATTE_DIR):
    # Bind static testbench annotations to the exact photo; a different frame
    # with the same PIC number can put these tiny regions on skin or eyelashes.
    profile = json.loads((profile_dir / "eye_regions.json").read_text(encoding="utf-8"))
    calibration = profile.get("calibration_size") if isinstance(profile, dict) else None
    if (not isinstance(calibration, list) or len(calibration) != 2
            or any(type(n) is not int or n < 1 for n in calibration)
            or not isinstance(profile.get("inputs"), dict)):
        raise ValueError("Invalid eye_regions.json calibration_size or inputs")
    key = hashlib.sha256(image_path.read_bytes()).hexdigest()
    apertures = profile.get("apertures", {})
    if not isinstance(apertures, dict):
        raise ValueError("Invalid eye_regions.json apertures")
    records = apertures.get(key, [])
    if not isinstance(records, list) or len(records) > 4:
        raise ValueError("Expected at most four eye contours")
    native = profile.get("native_apertures", {})
    if not isinstance(native, dict) or not isinstance(native.get(key, {}), dict):
        raise ValueError("Invalid native_apertures calibration")
    raster = f"{size[0]}x{size[1]}"
    contour_size = calibration
    if raster in native.get(key, {}):
        records = native[key][raster]
        if not isinstance(records, list) or not 1 <= len(records) <= 4:
            raise ValueError("Expected one to four native eye contours")
        contour_size = size
    if records:
        curves, warm_mask = scale_eye_apertures(records, contour_size, size)
        iris_table = profile.get("irises", {})
        if not isinstance(iris_table, dict):
            raise ValueError("Invalid eye_regions.json irises")
        irises = scale_eye_boxes(iris_table.get(key, []), calibration, size) if curves else []
        return [], curves, irises, warm_mask
    return scale_eye_boxes(profile["inputs"].get(key, []), calibration, size), [], [], 0


def scale_eye_boxes(boxes, calibration, size):
    ref_w, ref_h = calibration
    if not isinstance(boxes, list) or len(boxes) > 4:
        raise ValueError("Expected at most four calibrated eye regions")
    width, height = size
    regions = []
    for box in boxes:
        if not isinstance(box, list) or len(box) != 4 or any(type(c) is not int for c in box):
            raise ValueError("Eye region must contain four integer coordinates")
        x0, y0, x1, y1 = box
        if not (0 <= x0 < x1 <= ref_w and 0 <= y0 < y1 <= ref_h):
            raise ValueError("Eye region lies outside the calibration frame")
        regions.append((x0 * width // ref_w, y0 * height // ref_h,
                        (x1 * width + ref_w - 1) // ref_w, (y1 * height + ref_h - 1) // ref_h))
    return regions


def scale_eye_apertures(records, calibration, size):
    ref_w, ref_h = calibration
    width, height = size
    if min(ref_w, ref_h) < 2 or max(width, height) > 65536:
        raise ValueError("Unsupported eye contour raster")
    # Map centre coordinates, including both outermost pixels, to the new grid.
    def scale(value, src, dst):
        return (value * (dst - 1) + (src - 1) // 2) // (src - 1)

    apertures = []
    warm_mask = 0
    for record in records:
        if (not isinstance(record, list) or len(record) not in (11, 12)
                or any(type(v) is not int for v in record)):
            raise ValueError("Eye contour requires ten coordinates, a shade cap, and an optional warm flag")
        y0, y1, *xs, cap = record[:11]
        warm = record[11] if len(record) == 12 else 0
        if not 0 <= y0 < y1 < ref_h or cap not in (0, 1) or warm not in (0, 1):
            raise ValueError("Invalid eye contour height, shade cap or warm flag")
        if any(not 0 <= left <= right < ref_w for left, right in zip(xs[::2], xs[1::2])):
            raise ValueError("Eye contour row crosses or leaves the calibration frame")
        top, bottom = (scale(y, ref_h, height) for y in (y0, y1))
        if bottom > top:
            warm_mask |= warm << len(apertures)
            apertures.append((top, bottom, *(scale(x, ref_w, width) for x in xs), cap))
    return apertures, warm_mask


def write_eye_regions(work, regions, apertures=(), warm_mask=0):
    boxes = list(regions) + [(0, 0, 0, 0)] * (4 - len(regions))
    (work / "eye_regions.hex").write_text(
        "".join("".join(f"{coord:04X}" for coord in box) + "\n" for box in boxes), encoding="ascii")
    if apertures:
        # The high nibble carries active, shade-cap and warm-rim bits.
        words = []
        for i, row in enumerate(apertures):
            flags = 1 | (row[-1] << 1) | (((warm_mask >> i) & 1) << 2)
            words.append(f"{flags:X}" + "".join(f"{c:04X}" for c in row[:-1]))
        words.extend(["0" * 41] * (4 - len(words)))
        (work / "eye_curves.hex").write_text("\n".join(words) + "\n", encoding="ascii")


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


def preprocess_verilator(tools, size, frames, work, log, preserve_camera_gain=False, matte_six=False, eye_whites=False, eye_curves=False, eye_glints=False, surface_grade=False, all_frames=False):
    # Compile once per geometry and camera profile.
    width, height = size
    build = work / f"preprocess_{width}x{height}_gain{int(preserve_camera_gain)}_matte{int(matte_six)}_surface{int(surface_grade)}"
    binary = build / ("Vpreprocess_raw.exe" if sys.platform == "win32" else "Vpreprocess_raw")
    if not binary.is_file():
        run([tools["verilator"], "--binary", "--timing", "-Wno-fatal", "--Mdir", build,
             "--top-module", "preprocess_raw", f"-GFRAME_WIDTH={width}", f"-GFRAME_HEIGHT={height}",
             f"-GPRESERVE_CAMERA_GAIN={int(preserve_camera_gain)}", f"-GMATTE_SIX={int(matte_six)}", f"-GSURFACE_GRADE={int(surface_grade)}",
             *sources(".sv"), ROOT / "tb" / "preprocess_raw.sv"], work, log)
    out = work / "rtl_corrected.rgb"
    out.unlink(missing_ok=True)
    options = ["+EYE_WHITES"] if eye_whites else []
    if all_frames:
        options.append("+ALL_FRAMES")
    if eye_curves:
        options.append("+EYE_CURVES")
    if eye_glints:
        options.append("+EYE_GLINTS")
    run([binary, f"+FRAMES={frames}", "+INPUT=input.rgb", "+OUTPUT=rtl_corrected.rgb", *options],
        work, log, pass_marker="PREPROCESS_FRAME_PASS")
    if out.stat().st_size != width * height * 3 * (frames if all_frames else 1):
        raise ValueError("Truncated preprocessor output")


def simulate(name, tools, size, frames, work, log, save_image_balance, preserve_camera_gain=False, matte_six=False, eye_whites=False, eye_curves=False, eye_glints=False, surface_grade=False, live_matte=False, feedback_matte=False):
    live_matte = live_matte or feedback_matte
    replay = name != "questa"
    if replay:
        preprocess_verilator(tools, size, frames, work, log, preserve_camera_gain, matte_six, eye_whites, eye_curves, eye_glints, surface_grade, all_frames=live_matte)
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
                f"G_LIVE_MATTE={str(live_matte).lower()}", f"G_FEEDBACK_MATTE={str(feedback_matte).lower()}",
                f"G_MATTE_SIX={str(matte_six).lower()}",
                f"G_EYE_WHITES={str(eye_whites).lower()}",
                f"G_SURFACE_GRADE={int(surface_grade)}", f"G_EYE_CURVES={str(eye_curves).lower()}", f"G_EYE_GLINTS={str(eye_glints).lower()}"]
    if save_image_balance is not None:
        settings.append(f"G_SAVE_IMAGE_BALANCE={str(save_image_balance).lower()}")
    if replay:
        settings.extend(["G_PREPROCESSED_INPUT=true", f"G_FRAMES={frames if live_matte else 1}"])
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


def native_eye_profile(source, size, profile, work):
    """Stage the eye-page calibration for this JPEG and raster, if supplied."""
    from tools import surface_detail as detail
    import numpy as np

    raster = profile / "eye_shading" / f"{size[0]}x{size[1]}"
    if not raster.is_dir():
        return profile
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    path = raster / (digest + ".hex")
    if not path.is_file():
        return profile

    levels = range(detail.EYE_LEVEL, detail.DEPTH+1)
    rows = path.read_text(encoding="ascii").splitlines()
    wide_lid = rows[:1] == ["contour-offsets-v1"]
    if wide_lid:
        rows = rows[1:]
    if len(rows) != len(levels):
        raise ValueError(f"Expected {len(levels)} eye pages in {path}")
    pages = {}
    for level, row in zip(levels, rows):
        words = [int(word, 16) for word in row.split()]
        if len(words) != detail.eye_capacity(level):
            raise ValueError(f"Unexpected size for eye page {level} in {path}")
        if any(word < 0 or word >= 1 << 28 for word in words):
            raise ValueError(f"Invalid eye page word at level {level} in {path}")
        if level == detail.DEPTH and any(not 1 <= slot <= 30 for slot in words):
            raise ValueError(f"Invalid eye page palette slot in {path}")
        pages[level] = words

    staged = Path(tempfile.mkdtemp(prefix="eye_shading_", dir=work))
    for name in (*MATTE_ROMS, *surface_roms(3)):
        shutil.copyfile(profile / name, staged / name)
    for name, bank, fmt in detail.patched_eye_banks(profile, pages, wide_lid):
        np.savetxt(staged / name, bank, fmt=fmt)
    return staged


def process_image(stem, path, max_width, simulator, tools, work, results, log, Image, save_image_balance, balance_only=False, resolution=None, balance_profile="fixture", matte_six=False, eye_whites=False, surface_grade=False, profile_dir=MATTE_DIR, fit_matte=False, live_matte=False, feedback_matte=False):
    from tools.precluster_model import camera_gain_capture, corrected_frame, FRAMES
    import numpy as np

    live_matte = live_matte or feedback_matte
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
    if live_matte:
        (work / "corrected.rgb").write_bytes(reference)
        simulate(simulator, tools, size, FRAMES, work, log, save_image_balance,
                 preserve_camera_gain, live_matte=True, feedback_matte=feedback_matte)
        palette = (work / "live_palette.hex").read_text().splitlines()
        if len(palette) != 30:
            raise ValueError("Incomplete live palette readback")
        if feedback_matte:
            from tools.check_feedback_matte import check_feedback
            counts = check_feedback(work, size, FRAMES)
        else:
            from tools.check_live_matte import check
            counts = check((work / "previous_balance.rgb").read_bytes(), reference, size[0],
                           palette, (work / "output.rgb").read_bytes())
        say(f"{stem}: checked all 30 learned centroids and {size[0]*size[1]} output pixels", log)
        say(f"{stem} live skin centroids: " + " ".join(palette[:6]), log)
        say(f"{stem} skin-slot pixel counts: " + " ".join(map(str,counts)), log)
        captures = [(work / "output.rgb", stem + "_filtered.bmp")]
        if save_image_balance is not False:
            captures.append((work / "image_balance.rgb", stem + "_image_balance.bmp"))
    elif balance_only:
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
        regions, apertures, irises, warm_mask = [], [], [], 0
        if matte_six:
            from tools.matte_model import matte_frame
            if fit_matte:
                from tools.adaptive_matte import write_profile
                profile_dir = work / ("adaptive_" + stem)
                skin_colors = write_profile(corrected, profile_dir)
                say(f"{stem}: fitted six skin slots " +
                    " ".join(bytes(c).hex().upper() for c in skin_colors), log)
            if eye_whites:
                regions, apertures, irises, warm_mask = calibrated_eye_geometry(path, size, profile_dir)
                say(f"{stem}: {len(regions)} sclera box(es), {len(apertures)} contour(s), "
                    f"{len(irises)} iris region(s), warm mask 0x{warm_mask:X}", log)
                # Contour and box sclera modes are exclusive. In contour mode
                # the same coordinate ports can carry the optional iris bounds.
                write_eye_regions(work, irises if apertures else regions, apertures, warm_mask)
            if apertures and surface_grade == 3:
                profile_dir = native_eye_profile(path, size, profile_dir, work)
            palette = profile_dir / "matte_palette.hex"
            for rom in (MATTE_ROMS + surface_roms(surface_grade)):
                shutil.copyfile(profile_dir / rom, work / rom)
            styled = matte_frame(corrected, eye_regions=regions, eye_apertures=apertures,
                                 iris_regions=irises, eye_warm_mask=warm_mask, surface_grade=surface_grade, rom_directory=profile_dir)
            (work / "matte.rgb").write_bytes(styled.tobytes())
        else:
            palette = ROOT / "palettes" / (stem + ".hex")
        shutil.copyfile(palette, work / "palette.hex")
        (work / "corrected.rgb").write_bytes(reference)
        clustered = work / "output.rgb"
        balanced = work / "image_balance.rgb"
        for capture in (clustered, balanced):
            capture.unlink(missing_ok=True)
        say(f"{path.name}: {size[0]} x {size[1]}, palette {palette.name}", log)
        simulate(simulator, tools, size, FRAMES, work, log, save_image_balance, preserve_camera_gain, matte_six,
                 bool(regions or apertures), bool(apertures), bool(irises), surface_grade)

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
    parser.add_argument("--matte-profile-dir", type=Path, help="directory containing the matte ROMs and eye calibration")
    parser.add_argument("--adaptive-matte", action="store_true",
                        help="fit six skin and 24 scene colours per image, preserving the calibrated PIC4")
    parser.add_argument("--live-matte", action="store_true",
                        help="learn six skin and 24 scene centroids in streaming RTL")
    parser.add_argument("--feedback-matte", action="store_true",
                        help="train the live palette from clustered RGB and active-bank readback")
    grading = parser.add_mutually_exclusive_group()
    grading.add_argument("--surface-detail", dest="surface_grade", action="store_const", const=3,
                         help="use the compact fine-detail surface palette selector")
    grading.add_argument("--surface-bands", dest="surface_grade", action="store_const", const=2,
                         help="use the multiscale surface-band palette selector")
    grading.add_argument("--surface-grade", action="store_const", const=1, default=0, help="use the local surface palette profile")
    parser.add_argument("--eye-whites", action="store_true",
                        help="lift sclera within the six-tone profile's calibrated eye regions")
    parser.add_argument("--no-clustering", action="store_true",
                        help="simulate only rgb_image_balance and write its BMP")
    balance = parser.add_mutually_exclusive_group()
    balance.add_argument("--image-balance", dest="save_image_balance", action="store_true",
                         help="save the corrected frame alongside the clustered BMP")
    balance.add_argument("--no-image-balance", dest="save_image_balance", action="store_false",
                         help="save only the clustered BMP")
    parser.set_defaults(save_image_balance=None)
    parser.set_defaults(surface_grade=0)
    args = parser.parse_args()
    args.live_matte |= args.feedback_matte
    if args.live_matte:
        if any((args.matte_six,args.adaptive_matte,args.matte_profile_dir,args.eye_whites,
                args.surface_grade,args.no_clustering)):
            parser.error("--live-matte uses its own stream-generated palette and requires clustering")
        if args.balance_profile == "fixture":
            args.balance_profile = "camera"
    if args.adaptive_matte:
        if args.surface_grade or args.eye_whites:
            parser.error("--adaptive-matte selects the eye and surface modes per image")
        args.matte_six = True
    if args.matte_profile_dir and not args.matte_six:
        parser.error("--matte-profile-dir requires --matte-six")
    default_profile = ROOT / "profiles" / "pic4_beard_edge" if args.adaptive_matte else MATTE_DIR
    profile_dir = (args.matte_profile_dir or default_profile).resolve()
    if args.surface_grade and not args.matte_six:
        parser.error("surface grading requires --matte-six")
    if args.eye_whites and not args.matte_six:
        parser.error("--eye-whites requires --matte-six")
    if args.matte_six and args.no_clustering:
        parser.error("--matte-six requires clustering")
    if args.matte_six and not args.adaptive_matte:
        assets = (*MATTE_ROMS, "eye_regions.json") if args.eye_whites else MATTE_ROMS
        if args.surface_grade:
            assets = (*assets, *surface_roms(args.surface_grade))
        missing = [name for name in assets if not (profile_dir / name).is_file()]
        if missing and args.matte_profile_dir:
            parser.error(f"Missing {', '.join(missing)} in {profile_dir}")
        if missing:
            archive = "PIC4_PIC5_eye_regions_v2_profile.zip" if args.eye_whites else "PIC4_six_tone_matte_profile.zip"
            if args.surface_grade:
                archive = {1: "PIC4_surface_grade_profile.zip", 2: "PIC4_surface_bands_v2_profile.zip",
                           3: "PIC4_chin_strands_profile.zip"}[args.surface_grade]
            parser.error(f"Missing {', '.join(missing)}. Extract {archive} in the "
                         "rgb_kmeans_cluster_engine project folder. Profile files belong in rtl/matte/.")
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
    if args.live_matte:
        results /= "feedback_matte" if args.feedback_matte else "live_matte"
    if args.matte_six:
        results /= "matte_six"
    if args.eye_whites:
        results /= "eye_whites"
    if args.surface_grade:
        results /= {1: "surface_grade", 2: "surface_bands", 3: "surface_detail"}[args.surface_grade]
    if args.adaptive_matte:
        results /= "adaptive"
    elif args.matte_profile_dir:
        results /= profile_dir.name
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
            locked = set()
            if args.adaptive_matte:
                from tools.adaptive_matte import PIC4_SHA256
                locked = {path for _, path in photos if hashlib.sha256(path.read_bytes()).hexdigest() == PIC4_SHA256}
                if locked:
                    required = (*MATTE_ROMS, "eye_regions.json", *surface_roms(3))
                    if any(not (profile_dir / name).is_file() for name in required):
                        raise ValueError(f"Incomplete PIC4 beard-edge profile at {profile_dir}. "
                                         "The repository includes the complete profile in profiles/pic4_beard_edge/.")
            simulator, tools = simulator_tools(args.simulator, args.no_clustering)
            with tempfile.TemporaryDirectory(prefix="rgb_kmeans_") as tmp:
                work = Path(tmp)
                say(f"Compiling for {simulator}...", log)
                compile_design(simulator, tools, work, log, args.no_clustering)
                for count, (stem, path) in enumerate(photos, 1):
                    say(f"[{count}/{len(photos)}] Simulating {stem}", log)
                    use_pic4 = path in locked
                    balance_profile = args.balance_profile
                    if use_pic4:
                        say(f"{stem}: using the calibrated PIC4 beard-edge profile", log)
                        if balance_profile == "fixture":
                            balance_profile = "camera"
                    process_image(stem, path, args.max_width, simulator, tools, work, results, log,
                                  Image, args.save_image_balance, args.no_clustering, args.resolution,
                                  balance_profile, args.matte_six, args.eye_whites or use_pic4,
                                  3 if use_pic4 else args.surface_grade, profile_dir,
                                  fit_matte=args.adaptive_matte and not use_pic4, live_matte=args.live_matte,
                                  feedback_matte=args.feedback_matte)
            say(f"Completed {len(photos)} image(s).", log)
        except (OSError, ValueError, RuntimeError) as exc:
            say(f"ERROR: {exc}", log)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
