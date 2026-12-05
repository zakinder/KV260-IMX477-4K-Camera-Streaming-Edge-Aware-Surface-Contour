# Filter_Num_20 — Edge-preserving muted-matte painterly filter

This standalone simulation drives the supplied `painterly_matte_filter_top` with the twelve JPEGs copied from Filter_Num_1. It writes the DUT's RGB output as one 24-bit BMP per image at the original resolution. The filter applies a cross median, pedestal and color correction, three joint bilateral passes, and a BT.709 matte grade.

## Run on Windows

Open a command prompt with **64-bit Questa or ModelSim** on PATH. From this folder, run:

```cmd
run_img1_img12.cmd
```

The launcher compiles once and processes PIC1 through PIC12 in numerical order. Open `results\PIC1_filtered.bmp` through `results\PIC12_filtered.bmp`. Each supplied image is 2048×1152. To run PIC1 alone, use `run.cmd`. To run a different image, use a path such as `run.cmd "images\PIC5.JPG"`.

The transcript is written to `build\questa.log`. It reports progress every 128 output rows. Each frame replaces its result after the testbench checks the stream markers and the launcher checks the BMP byte count. A failure stops the batch and returns a nonzero exit code.

## Project files

| Location | Contents |
| --- | --- |
| `rtl/` | Ten supplied VHDL design files, including the package and top level |
| `tb/` | JPEG image testbench, Filter_Num_1 image I/O packages, and the supplied self-checking testbench |
| `sim/` | Compile order, compiler script, and Questa image runner |
| `images/` | The original PIC1–PIC12 JPEGs from Filter_Num_1 |
| `results/` | Completed RTL output BMPs |
| `build/` | Local simulator work library and log |
| `tools/` | Supplied Python fixed-point reference model and optional calibration tool |
| `reference/` | Golden BMP for the model's built-in 16×16 test pattern |
| `document/` | Formatted Word design report from the source ZIP |

The JPEG testbench uses the RGB888 stream's valid, SOF, EOL, and EOF signals, with twelve idle clocks between input lines. It decodes each JPEG in VHDL. Python is only needed to run the separate reference model.

## Built-in RTL self-check

From this project folder:

```cmd
vsim -c -do "do sim/compile.do; vsim work.tb_painterly_matte_filter_top; run -all; quit"
```

The supplied testbench checks two back-to-back 16×16 frames, eight pixel locations per frame, channel sums of 42609 / 39604 / 31706, and a 257-clock SOF latency. Its optional BMP mode and calibration procedure are described in the [design report](<document/Edge-Preserving Muted-Matte.docx>).

The integration makes the testbench's BMP header readable under VHDL-93 and zero-fills unused reciprocal-ROM addresses below the minimum valid weight sum of 256. All reachable filter coefficients and ROM entries are preserved.
