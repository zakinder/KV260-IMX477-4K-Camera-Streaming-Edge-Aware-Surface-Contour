"""Check the standalone chart JPEG stage against Pillow, including partial tiles."""
import io
from pathlib import Path
import subprocess
import tempfile

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SIZES = ((1, 1), (1, 9), (9, 1), (16, 8), (19, 13))


def reference(rgb):
    payload = io.BytesIO()
    Image.fromarray(rgb).save(payload, "JPEG", quality=100, subsampling=0)
    payload.seek(0)
    with Image.open(payload) as decoded:
        return np.array(decoded.convert("RGB"))


def check(width, height, temp):
    generator = np.random.default_rng(37677)
    inputs, expected = [], []
    extremes = np.array([[0, 0, 0], [255, 255, 255], [0, 0, 255], [255, 0, 0],
                         [0, 255, 0], [0, 255, 255], [255, 0, 255], [255, 255, 0]],
                        dtype=np.uint8)
    for profile in (1, 2, 1):
        frame = generator.integers(0, 256, (height, width, 3), dtype=np.uint8)
        count = min(width * height, len(extremes))
        frame.reshape(-1, 3)[:count] = extremes[:count]
        if width >= 16:
            frame[:8, 8:16] = [117, 195, 213]
        inputs.append(frame)
        expected.append(reference(frame) if profile == 1 else frame)

    obj = temp / f"obj_{width}x{height}"
    input_path, expected_path = temp / "input.rgb", temp / "expected.rgb"
    np.stack(inputs).tofile(input_path)
    np.stack(expected).tofile(expected_path)
    subprocess.run(["verilator", "--cc", "--exe", "--build", "-j", "2",
                    "--top-module", "matte_jpeg_q100", f"-GFRAME_WIDTH={width}",
                    f"-GFRAME_HEIGHT={height}", "--Mdir", obj,
                    ROOT / "rtl/matte_q100_vector.sv", ROOT / "rtl/matte_jpeg_q100.sv",
                    ROOT / "tb/check_jpeg_q100.cpp"], check=True)
    subprocess.run([obj / "Vmatte_jpeg_q100", str(width), str(height),
                    input_path, expected_path], check=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        for w, h in SIZES:
            check(w, h, Path(directory))
