"""Bit-exact scoreboard for drained-frame feedback simulation."""
import numpy as np

from .check_live_matte import SEEDS, highlight_queries, strand_queries, tone_continuity
from .live_portrait_context import queries


def surface_queries(raw, width):
    height = len(raw) // (3*width)
    graded = np.empty((height*width, 3), dtype=np.int16)
    family = np.empty(height*width, dtype=np.uint8)
    history = {}
    for row in range(0, height, 32):
        start = row*width
        end = min(row+32, height)*width
        graded[start:end], family[start:end] = queries(raw[3*start:3*end], width, history)
    # Ten halo rows cover both the four-row highlight and six-row strand history.
    # The portrait context and recursive tone pass retain full-frame history.
    detail = np.empty_like(graded)
    detail_family = np.empty_like(family)
    for row in range(0, height, 32):
        begin = max(0, row-10)*width
        start = row*width
        end = min(height, row+32)*width
        # The detail functions update their inputs. Preserve original halo rows
        # for the following block by writing into separate buffers.
        block = raw[3*begin:3*end]
        rgb, labels = highlight_queries(block, width, graded[begin:end].astype(np.int32), family[begin:end].copy(), light_neutrals=True)
        rgb, labels = strand_queries(block, width, rgb, labels)
        detail[start:end] = rgb[start-begin:]
        detail_family[start:end] = labels[start-begin:]
    del graded, family
    rgb = tone_continuity(raw, width, detail, detail_family).astype(np.int16, copy=False).reshape(-1, width, 3)
    labels = detail_family.reshape(-1, width)
    for x in range(1, width):
        left = rgb[:, x-1]
        current = rgb[:, x]
        same = (labels[:, x] == labels[:, x-1]) & (np.abs(left-current).max(axis=1) <= 64)
        current[same] = (3*left[same]+current[same]+2)//4
    return rgb.reshape(-1, 3), detail_family


def winners(rgb, labels, palette):
    result = np.empty(len(labels), dtype=np.uint8)
    groups = [(0, 6), (6, 18)] + [(i, i+2) for i in range(18, 30, 2)]
    for family, (first, end) in enumerate(groups):
        positions = np.flatnonzero(labels == family)
        for start in range(0, len(positions), 32768):
            selected = positions[start:start+32768]
            delta = rgb[selected, None] - palette[None, first:end]
            result[selected] = first + (delta*delta).sum(axis=2).argmin(axis=1)
    return result


def update(rgb, labels, palette):
    samples = rgb[::16].astype(np.int32)
    slots = winners(samples, labels[::16], palette)
    targets = (3*samples + palette[slots] + 2)//4
    result = palette.copy()
    for slot, incumbent in enumerate(palette):
        members = targets[slots == slot]
        if len(members) >= 4:
            proposed = members.sum(axis=0)//len(members)
            result[slot] = incumbent + np.clip(proposed-incumbent, -12, 12)
    return result


def read_banks(path, count):
    words = path.read_text(encoding="ascii").splitlines()
    if len(words) != count*30 or any(len(w) != 6 for w in words):
        raise ValueError(f"Incomplete bank history in {path.name}")
    return np.frombuffer(bytes.fromhex("".join(words)), np.uint8).reshape(count, 30, 3)


def check_feedback(work, size, frames):
    width, height = size
    nbytes = width*height*3
    banks = read_banks(work / "feedback_banks.hex", frames)
    palette = SEEDS.copy()
    previous = None
    with (work / "feedback_balance.rgb").open("rb") as f:
        for frame in range(frames):
            raw = f.read(nbytes)
            if len(raw) != nbytes:
                raise ValueError("Short feedback balance frame")
            if not np.array_equal(palette, banks[frame]):
                raise ValueError(f"Feedback palette mismatch on frame {frame+1}")
            if raw != previous:
                rgb, labels = surface_queries(raw, width)
                previous = raw
            if frame+1 < frames:
                palette = update(rgb, labels, palette)
        if f.read(1):
            raise ValueError("Unexpected data after final feedback balance frame")
    final_bank = read_banks(work / "live_palette.hex", 1)[0]
    if not np.array_equal(final_bank, palette):
        raise ValueError("Final active LUT readback mismatch")
    slots = winners(rgb, labels, palette)
    actual = np.fromfile(work / "output.rgb", dtype=np.uint8).reshape(-1, 3)
    if not np.array_equal(palette[slots], actual):
        raise ValueError("Feedback output differs from the nearest eligible centroid")
    return np.bincount(slots[labels == 0], minlength=6).tolist()


def main():
    """Preview a held balanced frame without launching an HDL simulator."""
    import argparse
    from pathlib import Path
    from PIL import Image

    parser = argparse.ArgumentParser(description=main.__doc__)
    parser.add_argument("balance", type=Path, help="RGB image captured after rgb_image_balance")
    parser.add_argument("output", type=Path, help="preview BMP or PNG")
    parser.add_argument("--frames", type=int, default=6, help="number of identical balanced frames")
    parser.add_argument("--reference", type=Path, help="optional reference at the same resolution")
    args = parser.parse_args()
    if args.frames < 1:
        parser.error("--frames must be positive")
    if args.output.suffix.lower() not in {".png", ".bmp"}:
        parser.error("choose a lossless BMP or PNG output")
    if any(p and p.resolve() == args.output.resolve() for p in (args.balance, args.reference)):
        parser.error("choose a distinct output path")
    with Image.open(args.balance) as image:
        width, height = image.size
        rgb, family = surface_queries(image.convert("RGB").tobytes(), width)
    palette = SEEDS.copy()
    for _ in range(1, args.frames):
        palette = update(rgb, family, palette)
    slots = winners(rgb, family, palette)
    output = palette[slots].astype(np.uint8).reshape(height, width, 3)
    if args.reference:
        with Image.open(args.reference) as reference:
            if reference.size != (width, height):
                parser.error("balance and reference dimensions must match")
            target = np.asarray(reference.convert("RGB"), dtype=np.int16)
        print(f"Reference RGB MAE {np.abs(output-target).mean():.4f} codes")
    Image.fromarray(output).save(args.output)


if __name__ == "__main__":
    main()
