"""Run the live Filter_Num_11 variant on two consecutive PIC4 frames."""
from pathlib import Path
import hashlib
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
PARENT = ROOT.parent


def main():
    src, = [p for p in (PARENT / "images").iterdir()
            if p.stem.lower() == "pic4" and p.suffix.lower() in (".jpg", ".jpeg")]
    with Image.open(src) as source, Image.open(PARENT / "results/PIC4_filtered.bmp") as baseline:
        assert source.size == baseline.size == (2048, 1152)
        output = ROOT / "results"
        output.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory() as temp:
            work = Path(temp)
            (work / "input.rgb").write_bytes(source.convert("RGB").tobytes())
            subprocess.run(["iverilog", "-g2012", "-s", "tb_live_matte", "-o", "capture.vvp",
                            ROOT / "axis_live_matte.sv", ROOT / "tb_live_matte.sv"], cwd=work, check=True)
            subprocess.run(["vvp", "capture.vvp", "+INPUT=input.rgb", "+OUTPUT=out.rgb",
                            "+WIDTH=2048", "+HEIGHT=1152"], cwd=work, check=True)
            raw = (work / "out.rgb").read_bytes()
            assert len(raw) == 2048 * 1152 * 3
        print("RTL frame 2 RGB24 SHA256", hashlib.sha256(raw).hexdigest())
        adaptive = Image.frombytes("RGB", source.size, raw)
        adaptive.save(output / "PIC4_live_adaptive.bmp")
        board = Image.new("RGB", (4096, 1192), "white")
        draw = ImageDraw.Draw(board)
        for x, label, frame in ((0, "Figure 1  |  Current PIC4_filtered.bmp", baseline),
                                (2048, "Figure 2  |  Live adaptive RTL, frame 2", adaptive)):
            draw.text((x + 12, 12), label, fill="black", font=ImageFont.truetype("DejaVuSans.ttf", 27))
            board.paste(frame, (x, 40))
        board.save(output / "PIC4_comparison.png")


if __name__ == "__main__":
    main()
