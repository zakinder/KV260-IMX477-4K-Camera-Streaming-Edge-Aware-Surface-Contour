"""Synthesize the integrated VHDL, then simulate the resulting digital netlist."""
from pathlib import Path
import shutil
import subprocess


def simulate_netlist(width, height, stalls, build, log, sources, smooth_pairs=2):
    """Use the same input.rgb, base.rgb and result.rgb contract as tb_fusion."""
    top = "designer10_fusion_axis"
    for tool in ("ghdl", "verilator"):
        if not shutil.which(tool):
            raise RuntimeError(f"{tool} must be on PATH for the Verilator flow")
        log.write(subprocess.check_output([tool, "--version"], text=True))

    def run_command(args, output=None):
        args = [str(arg) for arg in args]
        log.write(" ".join(args) + "\n")
        log.flush()
        subprocess.run(args, cwd=build, check=True,
                       stdout=log if output is None else output, stderr=log)

    run_command(["ghdl", "-a", "--std=08", *sources])
    with (build / "net.v").open("w", encoding="utf-8") as netlist:
        run_command(["ghdl", "--synth", "--std=08", f"-gG_WIDTH={width}",
                     f"-gG_HEIGHT={height}", f"-gG_SMOOTH_PAIRS={smooth_pairs}",
                     "--out=verilog", top], netlist)
    capture = Path(__file__).with_name("netlist_capture.cpp").resolve()
    run_command(["verilator", "--cc", "--exe", "--build", "-j", "4", "-Wno-fatal",
                 "--top-module", top, "-CFLAGS", "-O2", "net.v", capture])
    executable = build / "obj_dir" / ("V" + top)
    args = [str(executable), str(width), str(height), "input.rgb", "base.rgb", "result.rgb"]
    if stalls:
        args.append("--stalls")
    message = subprocess.check_output(args, text=True, cwd=build, stderr=subprocess.STDOUT)
    log.write(message)
    print(message, end="", flush=True)
    return "PASS synthesized netlist" in message
