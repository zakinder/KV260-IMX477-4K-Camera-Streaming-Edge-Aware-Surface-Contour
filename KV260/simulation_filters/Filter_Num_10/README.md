# Filter_Num_10 — Flatten3

A VHDL-2008 streaming approximation of the Designer6 Flatten3 portrait filter for the KV260 RGB10 camera pipeline. The hardware calculates both blend inputs from the current pixel neighborhood and applies the 40% base / 60% refined mix once. Only the testbench reads JPEGs and reference files. The hardware uses line buffers, integer arithmetic and the same interface as Filter_Num_1.

## Run a frame in Questa

From this directory with Questa on PATH, run one of the following commands.

```bat
run.cmd
run.cmd "reference/Designer6/PIC4.jpg"
run_img1_img12.cmd
```

The default is `results/PIC1_filtered.bmp`. The second command writes `results/PIC4_filtered.bmp`. The batch command runs PIC1 through PIC12. Designer6 contains the camera inputs `PIC4.jpg`, `PIC5.jpg`, and `PIC6.jpg` alongside their `*_Flatten3.png` appearance targets. These three JPEGs are byte-identical to the corresponding uppercase-extension files under `images/`. They capture the effect of the IMX477 settings but contain no numerical gain or exposure metadata.

## Verify the RTL pixels

The first command below needs GHDL and Python 3. The second also needs NumPy and Pillow. Repeat with PIC5 and PIC6 for the other Designer6 comparisons.

```sh
python sim/run_ghdl.py reference/Designer6/PIC4.jpg --stalls --decoded-bmp results/PIC4_decoded.bmp
python tools/check_pixels.py results/PIC4_decoded.bmp results/PIC4_filtered.bmp --jpeg reference/Designer6/PIC4.jpg --reference reference/Designer6/PIC4_Flatten3.png
python sim/run_stream_checks.py
```

The testbench decodes the actual JPEG in VHDL, drives the 32-bit RGB10 board wrapper, and writes accepted output transfers to a BMP. The checker reconstructs the expected image independently from the decoder capture, including its exact border pixels. It reports Designer6 visual error separately. The last command exercises changing frame sizes, enable/bypass, reset, source gaps and backpressure; it compares every accepted output word against an uninterrupted run.

## Datapath and board interface

| Stage | Implementation |
|---|---|
| RGB10 wrapper | `axis_flatten3` uses the Filter_Num_1 enable-at-SOF and end-of-frame drain logic. It captures active dimensions on entry to a filtered frame. |
| Surface smoothing | Two instances of `axis_surface_pass` score four overlapping 3×3 regions in a 5×5 window. Tap spacings 1 and 3 address fine noise and broader surfaces. The stages preserve input-dependent boundaries. |
| Aligned base and refined samples | `flatten3_tone` uses one further window at spacing 2. A near cross rejects dissimilar colors; an outer cross detects opposing luma changes and isolated peaks. The base retains center chroma. The refined candidate smooths local chroma and weakly quantizes shading. |
| Blend and finish | Each 8-bit channel uses `floor((2 × base + 3 × refined + 2) / 5)`. A midtone lift, highlight shoulder, chroma adjustment and bounded edge enhancement approximate the finishing step. The Windows slider values in the reference are Saturation +35, Warmth −23, Tint −5 and Sharpness +82. |
| RGB10 output | Packing is R[29:20], G[19:10], B[9:0]. The enabled core takes the upper eight bits of each channel and zero-fills the two low bits on output. Bypass preserves the entire input word. |

The top defaults to `G_MAX_WIDTH=3840`, `G_MAX_HEIGHT=2160` and `DATA_WIDTH=32`. Supply `dimensions[31:16]=height`, `dimensions[15:0]=width`, TUSER at the first pixel and TLAST at every line end. A zero or oversized dimension bypasses the frame. Assert active-low synchronous reset before sending a complete frame. The source must hold its word and sidebands while stalled. Dimensions and enable are synchronous controls.

The three windows store **24 RGB888 line equivalents** in total, or **270 KiB** of logical line history at width 3840. Each window can accept one interior pixel per clock. Right/bottom border replication and frame draining introduce stalls; allow clock and buffering margin for the actual camera stream. Compile the first six entries of `sim/sources.txt` into the same VHDL library for synthesis. The `ram_style` attribute is a Vivado inference hint.

See the [board build and shared RTL guide](document/KV260.md) for the opt-in VFP build and existing control registers.

## Verification results

The three Designer6 appearance targets are generated renderings. The pixel-exact acceptance check is against the independent integer model of the RTL. For the appearance comparison, RGB mean absolute error (MAE) is on the 0–255 scale. PSNR is in dB.

| Image | Decoded input → target MAE | RTL → target MAE | Decoded input → target PSNR | RTL → target PSNR |
|---|---:|---:|---:|---:|
| PIC4 | 31.009 | 17.127 | 16.326 | 19.901 |
| PIC5 | 20.451 | 10.596 | 19.634 | 23.410 |
| PIC6 | 16.225 | 13.499 | 21.448 | 23.106 |

![Camera input, RTL output and Designer6 reference for PIC4, PIC5 and PIC6](results/Designer6_comparison.jpg)

The lossless PNGs under `results/` preserve the pixels captured from the RTL. PIC5 has the lowest average error. On PIC4 the rendered target has more distinct individual beard hairs and cleaner eye shading than the camera input supplies. On PIC6 the RTL retains more of the original illumination and fleece texture.

| RTL or integration check | Result |
|---|---|
| NVC 1.23.1, individual 2048 × 1152 camera frames | PIC1 and each Designer6 input passed. Per frame, 2,359,296 pixels, 1 SOF, 1,152 EOL and 1,016,351 blocked output cycles. Every pixel matched the independent model. |
| Source fidelity | For PIC4, PIC5 and PIC6, the maximum VHDL decoder difference from Pillow was 3 levels; mean absolute channel differences were 0.02645, 0.02772 and 0.02647. |
| GHDL 5.0.1 board-wrapper regression | 13 frames; 4,327 accepted transfers. The continuous and stalled streams matched exactly, including full-precision bypass. The stressed run held output data and sidebands across 4,265 blocked cycles. |
| Boundary cases | Reset during an active frame, changing dimensions and enable, repeated frames after unrelated inputs, 1×1, single-column and single-row frames passed. |
| GHDL synthesis front end | Default 3840 × 2160 top elaborated and synthesized; nine 3840-deep RAM banks inferred. A small-instance synthesized netlist also matched the behavioral RGB10 stream under stalls. |
| Packaged VFP | GHDL elaborated the board IP and ran its AXI-Lite and dual-VDMA testbench with the Flatten3 package. See [board validation](document/KV260.md). |
| 3840 × 2160 active video | A synthetic flat field passed the integer model at all 8,294,400 pixels, including borders, with 1 SOF and 2,160 EOL. Input RGB888 (60,120,180) produced (60,141,221) across the frame. |

Vivado 2022.1 post-route timing, device utilization, live camera behavior and output frame rate require a board build and hardware measurement. The Windows Questa scripts are supplied; the recorded runs used NVC and GHDL.
