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
from sklearn.tree import DecisionTreeClassifier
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



def pack(rgb):
    return rgb.astype(np.int32) @ np.array([65536, 256, 1], dtype=np.int32)


def unpack(codes):
    return ((codes[:, None] >> np.array([16, 8, 0])) & 255).astype(np.uint8)


def palette(rgb, count):
    """Anchor frequent exact colors and fit Lloyd centers to the other tones."""
    codes, population = np.unique(pack(rgb), return_counts=True)
    unique = unpack(codes)
    if len(codes) <= count:
        return unique

    # The same distance rule must distinguish neighboring JPEG plateau codes.
    # Holding frequent exact colors fixed keeps them from collapsing together.
    order = np.lexsort((codes, -population))
    fixed = unique[order[:3 * count // 5]]
    bins, inverse = np.unique((unique.astype(np.int32) // 4) @ [4096, 64, 1],
                              return_inverse=True)
    bin_pop = np.bincount(inverse, weights=population)
    means = np.column_stack([np.bincount(inverse, weights=channel * population) / bin_pop
                             for channel in unique.T])
    distances = cKDTree(fixed).query(means)[0]
    weights = bin_pop ** .78 * np.minimum(distances / 6, 1)
    free_count = min(count - len(fixed), np.count_nonzero(weights))
    if free_count == 0:
        return fixed
    initial = KMeans(n_clusters=free_count, init="k-means++", n_init=2, random_state=184)
    initial.fit(means, sample_weight=weights)
    centers = np.vstack([fixed, initial.cluster_centers_])
    weights = population ** .85
    for _ in range(4):
        assignment = cKDTree(centers).query(unique)[1]
        total = np.bincount(assignment, weights=weights, minlength=len(centers))
        updated = np.column_stack([np.bincount(assignment, weights=channel * weights,
                                               minlength=len(centers)) for channel in unique.T])
        free = np.flatnonzero((np.arange(len(centers)) >= len(fixed)) & (total > 0))
        centers[free] = updated[free] / total[free, None]

    # Select an observed representative inside each free cluster. Pick stable
    # plateau colors while retaining chromatic coverage throughout the gamut.
    assignment = cKDTree(centers).query(unique)[1]
    for k in range(len(fixed), len(centers)):
        members = np.flatnonzero(assignment == k)
        if len(members):
            distance = np.linalg.norm(unique[members] - centers[k], axis=1)
            merit = np.log1p(population[members]) - .1 * distance
            centers[k] = unique[members[np.argmax(merit)]]
    return np.unique(np.rint(centers).astype(np.uint8), axis=0)


def leaf_representatives(model, deployed, augmented, target):
    """Minimize channel absolute error plus an explicit penalty for unequal RGB."""
    # Augmented samples have quarter weight. They provide a fallback in leaves
    # that are rare in the unperturbed camera frames.
    transfer = model.apply(deployed)
    training = model.apply(augmented)
    ids = np.concatenate((transfer, training))
    weights = np.repeat([4, 1], len(target))
    all_target = np.vstack((target, target))
    order = np.argsort(ids, kind="stable")
    sorted_ids = ids[order]
    table = {}
    levels = np.arange(256)
    for group in np.split(order, np.flatnonzero(np.diff(sorted_ids)) + 1):
        y, w = all_target[group], weights[group]
        codes, membership = np.unique(pack(y), return_inverse=True)
        population = np.bincount(membership, weights=w)
        candidates = unpack(codes)

        # Each channel's cumulative histogram evaluates absolute error at all
        # 256 candidate values, so observed triples can be compared exactly.
        hist = np.stack([np.bincount(channel, weights=w, minlength=256) for channel in y.T])
        mass = hist.cumsum(axis=1)
        moment = (hist * levels).cumsum(axis=1)
        loss = 2 * (levels * mass - moment) + moment[:, -1, None] - w.sum() * levels
        total_error = loss[np.arange(3), candidates].sum(axis=1) / 3
        score = total_error - 45 * population
        table[ids[group[0]]] = int(codes[np.argmin(score)])
    return table


def prepare_samples(inputs, references, numbers):
    clean, perturbed, targets = [], [], []
    for number in numbers:
        source, target = read_pair(inputs, references, number)
        rng = np.random.default_rng(120 + number)
        n = 140000 if number == 1 else 100000
        rows = rng.integers(0, source.shape[0], n)
        cols = rng.integers(0, source.shape[1], n)
        fine = local_frame(denoise(source))
        coarse = broad_color(fine)
        local = features(fine[rows, cols])
        broad_rgb = coarse[rows, cols // 8].astype(np.int16)
        broad = features(broad_rgb)
        clean.append(np.column_stack((local, broad, local - broad)))
        if number != 1:
            mask = rng.random(n) < .8
            light = rng.normal(0, 7.8, (n, 1)).round().astype(np.int16)
            tint = rng.normal(0, 3.35, (n, 3)).round().astype(np.int16)
            broad_rgb[mask] = np.clip((broad_rgb + light + tint)[mask], 0, 255)
        broad = features(broad_rgb)
        perturbed.append(np.column_stack((local, broad, local - broad)))
        targets.append(target[rows, cols])
    return np.vstack(clean), np.vstack(perturbed), np.vstack(targets)


def fit(inputs, references, numbers, leaf_limit, palette_size, min_samples_leaf=60):
    clean, augmented, target = prepare_samples(inputs, references, numbers)
    return fit_samples(clean, augmented, target, leaf_limit, palette_size, min_samples_leaf)


def fit_samples(clean, augmented, target, leaf_limit, palette_size, min_samples_leaf):
    colors = palette(target, palette_size)
    labels = cKDTree(colors).query(target)[1]
    model = DecisionTreeClassifier(max_leaf_nodes=leaf_limit, max_depth=19,
                                   min_samples_leaf=min_samples_leaf, random_state=1)
    weights = 1 + np.clip((np.ptp(target, axis=1).astype(float) - 70) / 64, 0, 1)
    model.fit(augmented, labels, sample_weight=weights)
    return model.tree_, leaf_representatives(model, clean, augmented, target)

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


def predicate(feature, limit):
    if feature.startswith("relative_"):
        width = 10
    elif feature.removeprefix("broad_") in ("red_green", "green_blue", "red_blue"):
        width = 9
    else:
        return f"{feature} <= 8'd{limit}"
    sign = "-" if limit < 0 else ""
    return f"{feature} <= {sign}{width}'sd{abs(limit)}"


def portrait_rtl(low, standard):
    """Generate two stallable decision stages and a shared palette-code decoder."""
    colors = set()

    def collect(node):
        if isinstance(node, int):
            colors.add(node)
        else:
            _, _, left, right = node
            collect(left)
            collect(right)

    collect(low)
    collect(standard)
    palette = {color: i for i, color in enumerate(sorted(colors))}
    width = max(1, (len(palette) - 1).bit_length())
    lines = [HEADER, "", "    // Stage 1 resolves the deeper subtrees to compact palette indices."]
    lower_nodes = {}
    upper_nodes = {}
    registered_nodes = {}
    registered_tests = {}

    def code(color):
        return f"{width}'d{palette[color]}"

    def lower(node):
        if isinstance(node, int):
            return code(node)
        if node not in lower_nodes:
            feature, limit, left, right = node
            yes, no = lower(left), lower(right)
            name = f"subtree_{len(lower_nodes)}"
            lines.append(f"    wire [{width-1}:0] {name} = ({predicate(feature, limit)}) ? {yes} : {no};")
            lower_nodes[node] = name
        return lower_nodes[node]

    def register(source, name, size):
        lines.append(f"    reg {size}{name};")
        lines.append(f"    always @(posedge aclk) if (advance) {name} <= {source};")
        return name

    def upper(node, levels):
        if isinstance(node, int):
            return code(node)
        if levels == 0:
            if node not in registered_nodes:
                source = lower(node)
                registered_nodes[node] = register(source, source + "_q", f"[{width-1}:0] ")
            return registered_nodes[node]

        key = node, levels
        if key not in upper_nodes:
            feature, limit, left, right = node
            test = predicate(feature, limit)
            if test not in registered_tests:
                name = f"test_{len(registered_tests)}_q"
                registered_tests[test] = register(f"({test})", name, "")
            yes, no = upper(left, levels-1), upper(right, levels-1)
            name = f"upper_{len(upper_nodes)}"
            lines.append(f"    wire [{width-1}:0] {name} = {registered_tests[test]} ? {yes} : {no};")
            upper_nodes[key] = name
        return upper_nodes[key]

    # The last seven decision levels nearest each root consume registered
    # predicate bits and registered lower subtree indices from the same pixel.
    low_index = upper(low, 7)
    standard_index = upper(standard, 7)
    register("low_key", "low_key_q", "")
    lines.extend(["", "    // Stage 2 selects the palette entry of the registered pixel.",
                  f"    wire [{width-1}:0] index = low_key_q ? {low_index} : {standard_index};",
                  "    reg [23:0] decoded;", "    always @* begin", "        case (index)"])
    for color, index in palette.items():
        lines.append(f"            {width}'d{index}: decoded = 24'h{color:06x};")
    lines.extend(["            default: decoded = 24'h000000;", "        endcase", "    end",
                  "    assign color = decoded;", "endmodule", ""])
    return "\n".join(lines)


HEADER = """// Generated by calibration/fit_portrait.py.
// The two color maps depend only on the selected grade and smoothed RGB.
module matte_portrait (
    input  wire        aclk,
    input  wire        advance,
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
        low = emit_tree(*fit(args.inputs, args.references, [1], 1408, 96, 44))
        standard = emit_tree(*fit(args.inputs, args.references, range(2, 11), 3072, 192, 60))
    args.out.write_text(portrait_rtl(low, standard))
    print(f"Generated {args.out}")


if __name__ == "__main__":
    main()
