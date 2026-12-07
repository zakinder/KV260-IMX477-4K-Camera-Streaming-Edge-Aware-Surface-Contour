"""Make a numbered PIC12 comparison and a lossless RGB histogram (Pillow)."""
import argparse
import csv
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageOps

def font(size):
    for name in ("arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()

def locate(stem, folders):
    for folder in folders:
        for ext in (".bmp", ".png", ".webp", ".jpg", ".jpeg"):
            path = folder / (stem + ext)
            if path.is_file():
                return path
    raise SystemExit(f"Cannot find {stem}. Supply the input and output paths as arguments.")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", nargs="?", type=Path)
    parser.add_argument("output", nargs="?", type=Path)
    args = parser.parse_args()
    source = args.source or locate("PIC12", [Path("images"), Path(".")])
    output = args.output or locate("PIC12_SurfacePortrait", [Path("results"), Path(".")])
    with Image.open(source) as a, Image.open(output) as b:
        original, result = a.convert("RGB"), b.convert("RGB")
    histogram = sorted(result.getcolors(result.width * result.height),
                       key=lambda item: (-item[0], item[1]))
    total = result.width * result.height
    assert sum(count for count, _ in histogram) == total
    base = output.parent
    table = base / "PIC12_Palette_Counts.csv"
    with table.open("w", newline="") as f:
        rows = csv.writer(f)
        rows.writerow(["Rank by usage", "Hex", "R", "G", "B", "Pixels", "Percent"])
        for rank, (count, rgb) in enumerate(histogram, 1):
            rows.writerow([rank, "#" + bytes(rgb).hex().upper(), *rgb, count, f"{100*count/total:.6f}"])
    # Show the most frequent entries if a non-quantized output is supplied.
    shown = histogram[:30]
    canvas = Image.new("RGB", (1440, 585 + 98*((len(shown)+5)//6)), "#f7f5f0")
    draw = ImageDraw.Draw(canvas)
    for x, label, im in [(24, "Figure 1   PIC12 input", original),
                         (730, "Figure 2   surface_contour_select output", result)]:
        draw.text((x, 20), label, fill="#20221e", font=font(25))
        draw.text((x, 56), f"{im.width} x {im.height}", fill="#54564f", font=font(18))
        preview = ImageOps.contain(im, (682, 395), Image.Resampling.LANCZOS)
        canvas.paste(preview, (x+(682-preview.width)//2, 87+(395-preview.height)//2))
    draw.text((24, 500), f"Figure 2 palette   |   {len(histogram):,} colors used   |   {total:,} output pixels",
              fill="#20221e", font=font(25))
    draw.text((24, 541), f"Swatches ranked by pixel count; showing {len(shown)}. CSV includes every output color.",
              fill="#54564f", font=font(18))
    for i, (count, rgb) in enumerate(shown):
        x, y = 24+232*(i%6), 583+98*(i//6)
        draw.rectangle((x, y, x+213, y+27), fill=rgb)
        draw.text((x, y+30), f"#{bytes(rgb).hex().upper()}   {count:,} px", fill="#20221e", font=font(17))
        draw.text((x, y+55), f"RGB {rgb}", fill="#54564f", font=font(16))
    figure = base / "PIC12_Comparison_and_Palette.png"
    canvas.save(figure)
    print(f"{len(histogram)} colors across {total:,} output pixels\n{figure}\n{table}")

if __name__ == "__main__":
    main()
