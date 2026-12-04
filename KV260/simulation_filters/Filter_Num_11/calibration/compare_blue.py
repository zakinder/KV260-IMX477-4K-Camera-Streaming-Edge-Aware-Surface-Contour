"""Compare two sets of Filter 11 captures against the same decoded A.4 references.

For each pixel, e = [B - (R+G)/2]capture - [B - (R+G)/2]reference, in RGB8 codes.
The positive and negative terms are mean(max(e, 0)) and mean(min(e, 0)) across
every pixel in the mask. Their sum is the signed mean. Percentages use the
same mask denominator. Empty masks have blank metric values. The changed
percentage counts pixels where any of the three captured channels changed.
"""
import argparse
import csv
import io
import tempfile
import zipfile
from contextlib import ExitStack
from pathlib import Path

import numpy as np
from PIL import Image


METRICS = (
    'signed_blue_error', 'mean_abs_blue_error', 'mean_positive_blue_error',
    'mean_negative_blue_error', 'pct_blue_over4', 'pct_blue_under4',
    'pct_exact_rgb', 'rgb_mae',
)
MASKS = ('all', 'neutral', 'warm', 'cool')


def color_masks(target):
    """Fixed reference masks. Warm is a color range, without face detection."""
    r, g, b = np.moveaxis(target, -1, 0)
    y = (r + 2*g + b) // 4
    span = target.max(axis=2) - target.min(axis=2)
    return {
        'all': None,
        'neutral': (span <= 12) & (y >= 32) & (y <= 223),
        'warm': (r > g) & (g > b) & (r-g >= 5) & (r-g <= 65) & (g-b <= 55)
                & (y >= 40) & (y <= 225),
        'cool': (b >= r+8) & (b >= g+4),
    }


def error_sums(d):
    # Twice the relative-blue error is an exact integer even for half-code errors.
    e2 = 2*d[:, 2] - d[:, 0] - d[:, 1]
    return [
        e2.sum(), np.abs(e2).sum(), np.maximum(e2, 0).sum(), np.minimum(e2, 0).sum(),
        (e2 > 8).sum(), (e2 < -8).sum(), np.all(d == 0, axis=1).sum(), np.abs(d).sum(),
    ]


def totals():
    return {name: np.zeros(2 + 2*len(METRICS), dtype=np.int64) for name in MASKS}


def measure(before, after, reference):
    if before.size != reference.size or after.size != reference.size:
        raise ValueError(f'Capture sizes {before.size}, {after.size} differ from reference {reference.size}')
    before, after, reference = (im.convert('RGB') for im in (before, after, reference))
    sums = totals()
    width, height = reference.size
    for start in range(0, height, 128):
        box = (0, start, width, min(start+128, height))
        a, b, target = (np.asarray(im.crop(box), dtype=np.int16) for im in (before, after, reference))
        changed = np.any(a != b, axis=2)
        d0, d1 = a-target, b-target
        for name, mask in color_masks(target).items():
            if mask is None:
                count, edits = changed.size, changed.sum()
                old, new = d0.reshape(-1, 3), d1.reshape(-1, 3)
            else:
                count, edits = mask.sum(), np.count_nonzero(changed & mask)
                old, new = d0[mask], d1[mask]
            sums[name] += np.array([count, edits, *error_sums(old), *error_sums(new)], dtype=np.int64)
    return sums


def write_rows(writer, label, sums):
    factors = np.array([.5, .5, .5, .5, 100, 100, 100, 1/3])
    for name, row in sums.items():
        count, changed = row[:2]
        if count:
            stats = row[2:].reshape(2, len(METRICS)) * factors / count
            formatted = [f'{100*changed/count:.6f}', *(f'{v:.6f}' for v in stats.T.ravel())]
        else:
            formatted = [''] * (1 + 2*len(METRICS))
        writer.writerow([label, name, count, *formatted])


def compare(before, after, references, out):
    portrait = totals()
    with ExitStack() as stack:
        archive = None
        if not references.is_dir():
            archive = stack.enter_context(zipfile.ZipFile(references))
        out.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile('w', encoding='utf-8', newline='', dir=out.parent,
                                         suffix='.csv', delete=False) as f:
            draft = Path(f.name)
            stack.callback(draft.unlink, missing_ok=True)
            writer = csv.writer(f)
            paired = [label + key for key in METRICS for label in ('previous_', 'updated_')]
            writer.writerow(['picture', 'reference_mask', 'pixels', 'pct_changed_rgb', *paired])
            for i in range(1, 13):
                name = f'PIC{i}_filtered'
                if archive is None:
                    target = references / (name + '.jpg')
                else:
                    matches = [p for p in archive.namelist() if Path(p).name.lower() == (name+'.jpg').lower()]
                    if len(matches) != 1:
                        raise ValueError(f'Expected one {name}.jpg in {references}, found {len(matches)}')
                    target = io.BytesIO(archive.read(matches[0]))
                with Image.open(before/(name+'.bmp')) as a, Image.open(after/(name+'.bmp')) as b, Image.open(target) as t:
                    sums = measure(a, b, t)
                write_rows(writer, f'PIC{i}', sums)
                if i <= 10:
                    for key in MASKS:
                        portrait[key] += sums[key]
            write_rows(writer, 'PORTRAITS', portrait)
        draft.replace(out)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--before', type=Path, required=True, help='directory of twelve earlier RTL BMPs')
    p.add_argument('--after', type=Path, required=True, help='directory of twelve revised RTL BMPs')
    p.add_argument('--references', type=Path, required=True, help='directory or ZIP of twelve A.4 reference JPEGs')
    p.add_argument('--out', type=Path, required=True, help='output scorecard CSV')
    args = p.parse_args()
    compare(args.before, args.after, args.references, args.out)
