"""Create an opt-in Flatten3 version of the KV260's packaged VFP for a fresh build."""
import argparse
from pathlib import Path
import re
import shutil
import tempfile
import xml.etree.ElementTree as ET


FILTER = Path(__file__).resolve().parents[1]
CORE_DIR = "src/edge_aware_surface_contour_filter"
RTL_UNITS = ("pic2_types", "axis_window5", "axis_surface_pass",
             "flatten3_tone", "flatten3_core", "axis_flatten3")
BOARD_NAMES = {"flatten3_tone": "axis_tone_contour",
               "flatten3_tone_taps": "axis_tone_contour",
               "flatten3_core": "pic2_filter_axis",
               "axis_flatten3": "surface_contour_select"}
SPIRIT = {"s": "http://www.spiritconsortium.org/XMLSchema/SPIRIT/1685-2009"}
VIEWS = ("xilinx_vhdlsynthesis_view_fileset", "xilinx_vhdlbehavioralsimulation_view_fileset")


def prepare(source, destination):
    slots = [f"{CORE_DIR}/{BOARD_NAMES.get(unit, unit)}.vhd" for unit in RTL_UNITS]
    manifest = (source / "component.xml").read_bytes()
    tree = ET.fromstring(manifest)
    for view in VIEWS:
        fileset = tree.find(f"s:fileSets/s:fileSet[s:name='{view}']", SPIRIT)
        names = [] if fileset is None else [
            entry.text for entry in fileset.findall("s:file/s:name", SPIRIT)]
        if [name for name in names if name in slots] != slots:
            raise ValueError(f"VFP catalog has incompatible source slots or compile order in {view}")

    # The file groups, top-level entity and AXI interfaces stay as packaged by
    # Vivado. Bump the catalog revision so IP Status can detect the variant.
    manifest, count = re.subn(rb"(<xilinx:coreRevision>)([0-9]+)(</xilinx:coreRevision>)",
                              lambda m: m[1] + str(int(m[2]) + 1).encode() + m[3], manifest)
    if count != 1:
        raise ValueError("Expected one numeric VFP coreRevision")

    destination.parent.mkdir(parents=True, exist_ok=True)
    aliases = re.compile(r"\b(" + "|".join(BOARD_NAMES) + r")\b", re.IGNORECASE)
    with tempfile.TemporaryDirectory(dir=destination.parent) as stage:
        package = Path(stage) / "vfp_2.0"
        shutil.copytree(source, package)
        for unit, slot in zip(RTL_UNITS, slots):
            rtl = (FILTER / "rtl" / f"{unit}.vhd").read_text(encoding="utf-8")
            if unit == "axis_window5":
                # Both IP-XACT file sets analyze this source slot before the filters.
                # The common history engine must precede its 5x5 compatibility wrapper.
                engine = FILTER / "rtl" / "axis_multiscale_window.vhd"
                rtl = engine.read_text(encoding="utf-8") + "\n" + rtl
            board_rtl = aliases.sub(lambda m: BOARD_NAMES[m[0].lower()], rtl)
            (package / slot).write_text(board_rtl, encoding="utf-8")
        # The VFP BFM also checks both VDMA outputs. Update the two filtered
        # frame signatures from tools/check_pixels.py; the bypass vectors stay
        # the original VFP vectors.
        bench = package / "tb" / "contour_vfp_tb.vhd"
        stimuli = bench.read_bytes()
        for old, new in ((b'85495A9F', b'C7CCBEF6'), (b'794E6653', b'73887511')):
            if stimuli.count(old) != 1:
                raise ValueError("Unexpected contour_vfp_tb signatures in source package")
            stimuli = stimuli.replace(old, new)
        bench.write_bytes(stimuli)
        (package / "component.xml").write_bytes(manifest)
        package.rename(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="new VFP package directory")
    parser.add_argument("--source-ip", type=Path, default=FILTER.parents[1] / "ip_lib/vfp_2.0",
                        help="existing VFP package (defaults to this checkout's ip_lib/vfp_2.0)")
    args = parser.parse_args()
    src, dst = args.source_ip.resolve(), args.destination.resolve()
    if dst.exists() or src in dst.parents:
        parser.error("Choose a new output directory outside the source IP package.")
    try:
        prepare(src, dst)
    except (OSError, ValueError, ET.ParseError) as error:
        parser.exit(1, f"VFP preparation failed: {error}\n")
    print(f"Prepared Flatten3 VFP package at {dst}")
