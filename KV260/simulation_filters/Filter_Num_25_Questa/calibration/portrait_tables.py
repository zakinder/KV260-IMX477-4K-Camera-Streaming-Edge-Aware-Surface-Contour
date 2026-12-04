"""Generate the registered decision tables and output palette of matte_portrait."""


def bits_for_count(count):
    return max(1, (count - 1).bit_length())


def index_refinements(grade_roots, depth):
    """Share identical decisions at a given depth and assign each RGB a single code."""
    levels = [{} for _ in range(depth)]
    palette = {}

    def visit(node, level):
        if isinstance(node, int):
            palette.setdefault(node, len(palette))
            if level > 0:
                return
        if node not in levels[level]:
            levels[level][node] = len(levels[level])
            if not isinstance(node, int):
                _, _, left, right = node
                visit(left, level + 1)
                visit(right, level + 1)

    for roots in grade_roots:
        for node in roots.values():
            visit(node, 0)
    return levels, palette


def rom_module(name, words, width):
    """One synchronous ROM per decision level; every bank accepts the clock enable."""
    address_width = bits_for_count(len(words))
    filename = f"matte_portrait_{name}.mem"
    lines = [
        f"module matte_portrait_{name} (",
        "    input wire aclk,",
        "    input wire advance,",
        f"    input wire [{address_width-1}:0] address,",
        f"    output reg [{width-1}:0] value",
        ");",
        f'    localparam INIT_FILE = {{`MATTE_PORTRAIT_ROM_PREFIX, "{filename}"}};',
        f'    (* rom_style = "block" *) reg [{width-1}:0] memory [0:{len(words)-1}];',
        "`ifndef SYNTHESIS",
        "    integer memory_file;",
        "`endif",
        "    initial begin",
        "`ifndef SYNTHESIS",
        '        memory_file = $fopen(INIT_FILE, "r");',
        '        if (memory_file == 0) $fatal(1, "Missing portrait coefficients: %s", INIT_FILE);',
        "        $fclose(memory_file);",
        "`endif",
        "        $readmemh(INIT_FILE, memory);",
        "    end",
        "    always @(posedge aclk) if (advance) value <= memory[address];",
        "endmodule",
        "",
    ]
    hex_digits = (width + 3) // 4
    data = "".join(f"{word:0{hex_digits}x}\n" for word in words)
    return lines, filename, data


def rom_instance(name, address, output_signal, width):
    return [
        f"    wire [{width-1}:0] {output_signal};",
        f"    matte_portrait_{name} bank_{name} (",
        f"        .aclk(aclk), .advance(advance), .address({address}), .value({output_signal})",
        "    );",
    ]


def emit_mapper(features, emit_tree, emit_index_frontend, low, standard, low_refined,
                standard_refined, depth=3):
    modules = []
    files = {}
    # Each first-stage leaf names a refinement tree or a single palette color.
    grades = (low, standard)
    roots = [{leaf: refinement.get(leaf, color) for leaf, color in colors.items()}
             for (_, colors), refinement in zip(grades, (low_refined, standard_refined))]
    levels, palette = index_refinements(roots, depth)
    trees = []
    for (tree, _), mapping in zip(grades, roots):
        ordinals = {leaf: levels[0][node] for leaf, node in mapping.items()}
        trees.append(emit_tree(tree, ordinals))
    lines = [emit_index_frontend(*trees, len(levels[0])),
             "    // Keep source descriptors aligned with the registered decision records."]

    # Signed horizontal and vertical edge sums are the widest descriptors.
    compare_bits = 13
    feature_bits = bits_for_count(len(features))
    palette_bits = bits_for_count(len(palette))
    pointer_bits = 1 + max(palette_bits, *(bits_for_count(len(level)) for level in levels))
    word_bits = feature_bits + compare_bits + 2 * pointer_bits
    terminal_bit = 1 << (pointer_bits - 1)
    bus_bits = compare_bits * len(features)
    lines.append(f"    wire [{bus_bits-1}:0] descriptors;")
    for index, feature in enumerate(features):
        offset = compare_bits * index
        lines.append(f"    assign descriptors[{offset} +: {compare_bits}] = {compare_bits}'({feature});")
    for stage in range(depth + 1):
        previous = "descriptors" if stage == 0 else f"desc_q{stage-1}"
        lines.extend([
            f"    reg [{bus_bits-1}:0] desc_q{stage};",
            f"    always @(posedge aclk) if (advance) desc_q{stage} <= {previous};",
        ])
    lines.append("")

    def pointer(node, level):
        if isinstance(node, int):
            return terminal_bit | palette[node]
        return levels[level][node]

    for stage, nodes in enumerate(levels):
        words = []
        for node in nodes:
            if isinstance(node, int):
                feature, threshold = 0, 0
                left = right = node
            else:
                feature, threshold, left, right = node
            condition = (feature << compare_bits) | (threshold % (1 << compare_bits))
            children = (pointer(left, stage + 1) << pointer_bits) | pointer(right, stage + 1)
            words.append((condition << (2 * pointer_bits)) | children)
        address_bits = bits_for_count(len(nodes))
        address = "index" if stage == 0 else f"next_{stage-1}[{address_bits-1}:0]"
        name = f"table_{stage}"
        lines.append(f"    // Refinement level {stage+1}: signed threshold, feature selector and two tagged child pointers.")
        module, filename, data = rom_module(name, words, word_bits)
        modules.extend(module)
        files[filename] = data
        lines.extend(rom_instance(name, address, f"record_{stage}", word_bits))
        lines.extend([
            f"    wire [{feature_bits-1}:0] selector_{stage} = record_{stage}[{word_bits-1} -: {feature_bits}];",
            f"    wire signed [{compare_bits-1}:0] value_{stage} = $signed(desc_q{stage+1}[{compare_bits}*selector_{stage} +: {compare_bits}]);",
            f"    wire signed [{compare_bits-1}:0] threshold_{stage} = $signed(record_{stage}[{2*pointer_bits} +: {compare_bits}]);",
            f"    wire [{pointer_bits-1}:0] branch_{stage} = (value_{stage} <= threshold_{stage}) ? record_{stage}[{pointer_bits} +: {pointer_bits}] : record_{stage}[0 +: {pointer_bits}];",
        ])
        if stage == 0:
            lines.append(f"    wire [{pointer_bits-1}:0] next_0 = branch_0;")
        else:
            # Shorter trees keep their terminal RGB index through the remaining stages.
            lines.extend([
                f"    reg [{pointer_bits-1}:0] previous_{stage};",
                f"    always @(posedge aclk) if (advance) previous_{stage} <= next_{stage-1};",
                f"    wire [{pointer_bits-1}:0] next_{stage} = previous_{stage}[{pointer_bits-1}] ? previous_{stage} : branch_{stage};",
            ])
        lines.append("")

    lines.append("    // Resolve the selected palette color with one synchronous ROM read.")
    address = f"next_{depth-1}[{palette_bits-1}:0]"
    module, filename, data = rom_module("colors", list(palette), 24)
    modules.extend(module)
    files[filename] = data
    lines.extend(rom_instance("colors", address, "selected_color", 24))
    lines.extend(["    assign color = selected_color;", "endmodule", ""])

    # The batch/Questa/Verilator runner executes in the filter directory.
    # Synthesis tools take the .mem sources alongside the RTL by basename.
    # External projects can override the prefix with a quoted path and trailing slash.
    lines.extend([
        "`ifndef MATTE_PORTRAIT_ROM_PREFIX",
        "`define MATTE_PORTRAIT_LOCAL_PREFIX",
        "`ifdef SYNTHESIS",
        '`define MATTE_PORTRAIT_ROM_PREFIX ""',
        "`else",
        '`define MATTE_PORTRAIT_ROM_PREFIX "rtl/"',
        "`endif",
        "`endif",
        "",
    ])
    lines.extend(modules)
    lines.extend([
        "`ifdef MATTE_PORTRAIT_LOCAL_PREFIX",
        "`undef MATTE_PORTRAIT_ROM_PREFIX",
        "`undef MATTE_PORTRAIT_LOCAL_PREFIX",
        "`endif",
        "",
    ])
    return "\n".join(lines), files
