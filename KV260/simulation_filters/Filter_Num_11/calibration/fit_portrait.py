"""Regenerate matte_portrait.sv from aligned RGB image pairs.

Example (the reference argument can also name a directory of extracted JPEGs):
    python calibration/fit_portrait.py ../Filter_Num_1/images Matte_Preview_12_JPEGs_2048x1152.zip

Only this offline development step requires numpy, Pillow, scipy and scikit-learn.
The generated hardware uses integer comparisons and constant colors.
"""
import argparse
import io
from pathlib import Path
import zipfile

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree
from sklearn.cluster import KMeans
from sklearn.tree import DecisionTreeRegressor
from threadpoolctl import threadpool_limits

FEATURES = ("red", "green", "blue", "red_green", "green_blue", "red_blue", "luma")


BROAD_FEATURES = tuple("broad_" + f for f in FEATURES)
DELTA_FEATURES = tuple("relative_" + f for f in FEATURES)
ALL_FEATURES = FEATURES + BROAD_FEATURES + DELTA_FEATURES


def broad_color(fine):
    """Decimated causal horizontal/vertical RGB averages with six fractional bits."""
    samples = fine[:, ::8, :].astype(np.int32) << 6
    for x in range(1, samples.shape[1]):
        previous = samples[:, x - 1, :]
        samples[:, x, :] = previous + ((samples[:, x, :] - previous + 16) >> 5)
    for y in range(1, samples.shape[0]):
        previous = samples[y - 1, :, :]
        samples[y, :, :] = previous + ((samples[y, :, :] - previous + 128) >> 8)
    return ((samples + 32) >> 6).astype(np.uint8)


def local_frame(rgb):
    padded = np.pad(rgb.astype(np.int16), ((2, 2), (2, 2), (0, 0)), mode="edge")
    row_sums = padded[:, :-4] + padded[:, 1:-3] + padded[:, 2:-2] + padded[:, 3:-1] + padded[:, 4:]
    total = row_sums[:-4] + row_sums[1:-3] + row_sums[2:-2] + row_sums[3:-1] + row_sums[4:]
    return ((total + 12) // 25).astype(np.uint8)


def features(rgb):
    red, green, blue = rgb.astype(np.int16).T
    return np.column_stack((red, green, blue, red - green, green - blue,
                            red - blue, (red + 2 * green + blue + 2) // 4))


def denoise(rgb):
    """Match the horizontal then vertical thresholded IIR used on portrait profiles."""
    result = rgb.astype(np.int16)
    for axis in (1, 0):
        scan = np.swapaxes(result, 0, axis)
        for line in range(1, len(scan)):
            previous = scan[line - 1]
            delta = scan[line] - previous
            steps = (np.abs(delta) + 7) // 8
            blend = previous + np.sign(delta) * steps
            close = np.max(np.abs(delta), axis=-1, keepdims=True) <= 20
            scan[line] = np.where(close, blend, scan[line])
    return result.astype(np.uint8)


def read_pair(inputs, references, number):
    name = f"PIC{number}"
    paths = [p for p in inputs.iterdir() if p.stem.lower() == name.lower()
             and p.suffix.lower() in (".jpg", ".jpeg", ".png")]
    if len(paths) != 1:
        raise ValueError(f"Expected one {name} in {inputs}")
    with Image.open(paths[0]) as im:
        source = np.array(im.convert("RGB"))
    refname = name + "_filtered.jpg"
    if references.is_dir():
        refpath = references / refname
    else:
        with zipfile.ZipFile(references) as archive:
            refpath = io.BytesIO(archive.read(refname))
    with Image.open(refpath) as im:
        target = np.array(im.convert("RGB"))
    if source.shape != target.shape:
        raise ValueError(f"Source and reference sizes differ for {name}")
    return source, target


def palette(rgb, count):
    # Balance the coverage of skin and neutrals with smaller colored objects.
    bins, inverse, population = np.unique((rgb.astype(np.int32) // 8) @ [1024, 32, 1],
                                          return_inverse=True, return_counts=True)
    means = np.column_stack([np.bincount(inverse, weights=ch, minlength=len(bins)) / population
                             for ch in rgb.T])
    clusters = KMeans(n_clusters=count, n_init=3, random_state=12).fit(means, sample_weight=population ** .8)
    centers = np.rint(clusters.cluster_centers_).astype(np.uint8)
    # A JPEG plateau can have several neighboring RGB codes. Choose an observed
    # representative so a flat region can match its decoded reference exactly.
    membership = cKDTree(centers).query(rgb)[1]
    for i in range(len(centers)):
        points = rgb[membership == i]
        nearby = points[np.max(np.abs(points.astype(int) - centers[i]), axis=1) <= 5]
        if len(nearby):
            centers[i] = most_frequent_color(nearby)
    return centers


def most_frequent_color(pixels):
    codes, counts = np.unique(pixels.astype(np.int32) @ [65536, 256, 1], return_counts=True)
    code = int(codes[np.argmax(counts)])
    return np.array((code >> 16, (code >> 8) & 255, code & 255), dtype=np.uint8)


def fit(inputs, references, numbers, leaf_limit, palette_size):
    source_samples, target_samples = [], []
    for number in numbers:
        source, target = read_pair(inputs, references, number)
        rng = np.random.default_rng(120 + number)
        rows = rng.integers(0, source.shape[0], 70000)
        cols = rng.integers(0, source.shape[1], 70000)
        fine = local_frame(denoise(source))
        coarse = broad_color(fine)
        local_features = features(fine[rows, cols])
        sampled_broad = coarse[rows, cols // 8].astype(np.int16)
        if number != 1:
            # Train the shared portrait grade across plausible changes in local
            # illumination and cast. The deployed filter has no noise source.
            perturbed = rng.random(len(rows)) < .8
            exposure_shift = rng.normal(0, 12, (len(rows), 1)).round().astype(np.int16)
            color_shift = rng.normal(0, 5.16, (len(rows), 3)).round().astype(np.int16)
            sampled_broad[perturbed] = np.clip((sampled_broad + exposure_shift + color_shift)[perturbed], 0, 255)
        broad_features = features(sampled_broad)
        source_samples.append(np.column_stack((local_features, broad_features, local_features - broad_features)))
        target_samples.append(target[rows, cols])
    x = np.vstack(source_samples)
    y = np.vstack(target_samples)
    colors = palette(y, palette_size)
    model = DecisionTreeRegressor(max_leaf_nodes=leaf_limit, max_depth=14,
                                   min_samples_leaf=150, random_state=1)
    model.fit(x, y, sample_weight=1 + np.clip((np.ptp(y, axis=1).astype(float) - 70) / 64, 0, 1))
    leaves = model.apply(x)
    order = np.argsort(leaves, kind="stable")
    nearest = cKDTree(colors)
    leaf_color = {}
    for group in np.split(order, np.flatnonzero(np.diff(leaves[order])) + 1):
        colors_at_leaf = y[group]
        center = np.median(colors_at_leaf, axis=0)
        chosen = colors[nearest.query(center)[1]]
        # Prefer the most frequent decoded plateau color when it is near the
        # conditional median and has support from several samples.
        nearby = colors_at_leaf[np.max(np.abs(colors_at_leaf - center), axis=1) <= 12]
        if len(nearby) > 10:
            mode = most_frequent_color(nearby)
            if np.count_nonzero(np.all(nearby == mode, axis=1)) >= max(3, len(group) * .005):
                chosen = mode
        leaf_color[leaves[group[0]]] = int(chosen.astype(int) @ [65536, 256, 1])
    return model.tree_, leaf_color


def emit_tree(tree, colors, node=0):
    if node in colors:
        return colors[node]
    left = emit_tree(tree, colors, tree.children_left[node])
    right = emit_tree(tree, colors, tree.children_right[node])
    if left == right:
        return left
    feature = ALL_FEATURES[tree.feature[node]]
    limit = int(np.floor(tree.threshold[node]))
    return feature, limit, left, right


def sv_netlist(tree, name):
    """Emit shared subtrees once, from leaves to root, without a runtime ROM."""
    wires = []
    emitted = {}

    def signal(node):
        if isinstance(node, int):
            return f"24'h{node:06x}"
        if node not in emitted:
            feature, limit, left, right = node
            yes = signal(left)
            no = signal(right)
            if feature.startswith("relative_"):
                threshold = ("-" if limit < 0 else "") + f"10'sd{abs(limit)}"
            elif feature.removeprefix("broad_") in ("red_green", "green_blue", "red_blue"):
                threshold = ("-" if limit < 0 else "") + f"9'sd{abs(limit)}"
            else:
                threshold = f"8'd{limit}"
            label = f"{name}_band_{len(wires)}"
            wires.append(f"    wire [23:0] {label} = ({feature} <= {threshold}) ? {yes} : {no};")
            emitted[node] = label
        return emitted[node]

    root = signal(tree)
    return wires, root


HEADER = """// Generated by calibration/fit_portrait.py.
// The two color maps depend only on the selected grade and smoothed RGB.
module matte_portrait (
    input  wire [23:0] rgb,
    input  wire [23:0] broad_rgb,
    input  wire        low_key,
    output wire [23:0] color
);
    wire [7:0] red = rgb[23:16];
    wire [7:0] green = rgb[15:8];
    wire [7:0] blue = rgb[7:0];
    wire signed [8:0] red_green  = $signed({1'b0, red}) - $signed({1'b0, green});
    wire signed [8:0] green_blue = $signed({1'b0, green}) - $signed({1'b0, blue});
    wire signed [8:0] red_blue   = $signed({1'b0, red}) - $signed({1'b0, blue});
    wire [9:0] weighted_sum = {2'b0, red} + {1'b0, green, 1'b0} + {2'b0, blue} + 10'd2;
    wire [7:0] luma = weighted_sum[9:2];
    wire [7:0] broad_red = broad_rgb[23:16];
    wire [7:0] broad_green = broad_rgb[15:8];
    wire [7:0] broad_blue = broad_rgb[7:0];
    wire signed [8:0] broad_red_green  = $signed({1'b0, broad_red}) - $signed({1'b0, broad_green});
    wire signed [8:0] broad_green_blue = $signed({1'b0, broad_green}) - $signed({1'b0, broad_blue});
    wire signed [8:0] broad_red_blue   = $signed({1'b0, broad_red}) - $signed({1'b0, broad_blue});
    wire [9:0] broad_sum = {2'b0,broad_red} + {1'b0,broad_green,1'b0} + {2'b0,broad_blue} + 10'd2;
    wire [7:0] broad_luma = broad_sum[9:2];"""
# Zero-extend unsigned channels, sign-extend the 9-bit chroma differences
# before subtracting so each relative feature fits the full [-510,510] range.
for feature in FEATURES:
    tag = "[8]" if feature in ("red_green", "green_blue", "red_blue") else None
    first = f"{{{feature}{tag}, {feature}}}" if tag else f"{{2'b00, {feature}}}"
    second = f"{{broad_{feature}{tag}, broad_{feature}}}" if tag else f"{{2'b00, broad_{feature}}}"
    HEADER += f"\n    wire signed [9:0] relative_{feature} = $signed({first}) - $signed({second});"
DEFAULT_OUTPUT = Path(__file__).resolve().parents[1] / "rtl" / "matte_portrait.sv"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path)
    parser.add_argument("references", type=Path)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    with threadpool_limits(limits=1):
        low = emit_tree(*fit(args.inputs, args.references, [1], 96, 24))
        standard = emit_tree(*fit(args.inputs, args.references, range(2, 11), 256, 64))
    dim_wires, dim_color = sv_netlist(low, "dim")
    std_wires, std_color = sv_netlist(standard, "std")
    lines = [HEADER, "", *dim_wires, "", *std_wires, "",
             f"    assign color = low_key ? {dim_color} : {std_color};", "endmodule", ""]
    args.out.write_text("\n".join(lines))
    print(f"Generated {args.out}")


if __name__ == "__main__":
    main()
