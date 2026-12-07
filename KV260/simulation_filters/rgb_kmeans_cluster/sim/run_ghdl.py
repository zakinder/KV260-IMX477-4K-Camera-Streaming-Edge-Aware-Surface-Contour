"""Compile the VHDL-2008 project and run its JPEG-to-BMP testbench. Python standard library only."""
import argparse
import os
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def jpeg_dimensions(path):
    # Read only the SOF0 dimensions to configure the hardware generics.
    # Entropy decoding, color conversion and pixel stimulus are done in VHDL.
    with path.open("rb") as stream:
        if stream.read(2) != b"\xff\xd8":
            raise ValueError(f"{path} is not a JPEG")
        while stream.read(1) == b"\xff":
            mark = stream.read(1)
            while mark == b"\xff":
                mark = stream.read(1)
            if mark in (b"", b"\xda", b"\xd9"):
                break
            length = int.from_bytes(stream.read(2), "big")
            if length < 2:
                break
            if mark == b"\xc0":
                header = stream.read(5)
                if len(header) == 5 and header[0] == 8:
                    return int.from_bytes(header[3:5], "big"), int.from_bytes(header[1:3], "big")
                break
            stream.seek(length - 2, 1)
    raise ValueError(f"{path} needs an 8-bit baseline JPEG (SOF0)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path, nargs="?", default=ROOT / "images/PIC1.JPG")
    parser.add_argument("--lut", type=Path, help="use the original fixed-LUT engine testbench")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--gaps", action="store_true", help="insert deterministic source-valid gaps")
    opts = parser.parse_args()
    ghdl = shutil.which(os.environ.get("GHDL", "ghdl"))
    if not ghdl:
        parser.error("Put ghdl on PATH or set GHDL to the executable path")
    if opts.input.suffix.lower() == ".bmp":
        with opts.input.open("rb") as stream:
            header = stream.read(54)
        if len(header) != 54 or header[:2] != b"BM":
            parser.error("Invalid BMP header")
        width = int.from_bytes(header[18:22], "little", signed=True)
        height = abs(int.from_bytes(header[22:26], "little", signed=True))
    else:
        width, height = jpeg_dimensions(opts.input)
    build = ROOT / "build/ghdl"
    build.mkdir(parents=True, exist_ok=True)
    output = (opts.output or ROOT / "results" / (opts.input.stem + "_filtered.bmp")).resolve()
    if output == opts.input.resolve() or (opts.lut and output == opts.lut.resolve()):
        parser.error("Choose a separate output file")
    output.parent.mkdir(parents=True, exist_ok=True)
    sources = (ROOT / "sim/sources.txt").read_text().splitlines()
    subprocess.run([ghdl, "-a", "--std=08", *[str(ROOT / f) for f in sources if f]], cwd=build, check=True)
    bench = ["tb_image", f"-gG_LUT={opts.lut.resolve()}"] if opts.lut else ["tb_surface_image"]
    subprocess.run([ghdl, "-r", "--std=08", *bench, f"-gG_INPUT={opts.input.resolve()}", f"-gG_OUTPUT={output}", f"-gG_WIDTH={width}",
                    f"-gG_HEIGHT={height}", f"-gG_GAPS={str(opts.gaps).lower()}", "--assert-level=error"],
                   cwd=build, check=True)
    print(output)


if __name__ == "__main__":
    main()

