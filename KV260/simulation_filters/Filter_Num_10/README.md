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

Two focused regressions cover the changes from the original Filter_Num_10.

```sh
python sim/run_surface_equivalence.py
python sim/run_adaptive_checks.py
```

The first uses GHDL and Git to compare the refactored surface pass with its earlier implementation cycle by cycle. An extracted copy can supply an earlier RTL directory with `--baseline-rtl`. The second uses GHDL, NumPy and Pillow to test flat, textured and structural neighborhoods, including both signs of the detail residual, a chromatic edge and all 256 neutral input levels.

With GHDL and NVC on PATH, `python sim/run_stream_checks.py --synth` also replays the stalled stream through the GHDL-generated netlist. It exercises the registered RAM address across the right border of a maximum-width frame.

For a before/after appearance check, point the first argument at a separate set of earlier captures. The baseline used here is commit `d6b44eb`. The command prefers the freshly simulated BMP if both a BMP and PNG are present. It checks for lower MAE and higher PSNR on PIC4 and PIC6, and requires both metrics on PIC5 to hold or improve.

```bat
python tools\compare_designer6.py R:\baseline\Filter_Num_10\results results
```

## Datapath and board interface

| Stage | Implementation |
|---|---|
| RGB10 wrapper | `axis_flatten3` uses the Filter_Num_1 enable-at-SOF and end-of-frame drain logic. It captures active dimensions on entry to a filtered frame. |
| Shared pixel history | One `axis_multiscale_window` supplies 49 distinct RGB samples and four outer luminance samples. It replicates borders once and uses a single AXI handshake for the aligned taps. |
| Fine and broad surfaces | Two parallel `axis_surface_math` lanes score four overlapping 3×3 regions on the **same raw frame**, at tap spacings 1 and 3. The surface estimate is their rounded mean. Twelve named arithmetic stages carry data, valid, SOF and EOL together. The fine lane also carries the raw center and cross samples. |
| Adaptive shading | The tone stage measures cross luminance range, maximum near-color distance, and the center-to-surface luminance residual. Center-to-surface weights are 1:7 for flat neighborhoods, 4:4 for texture and 7:1 at structural edges. An edge bypasses quantization and can restore half of the signed residual, limited to ±12 RGB8 codes. |
| Blend and finish | Each channel uses `floor((2 × base + 3 × refined + 2) / 5)`. The base uses a weak 16-code luminance step in flat regions. The refined candidate uses a weak 32-code step in flat regions and half that strength in texture. The finish applies a piecewise exposure curve, reduced chroma boost and a bounded green-cast correction. In red-dominant midtones, the opponent value `3G − R − 2B` distinguishes amber from pink. The green/blue reduction increases toward amber, with limits of 8/16 codes. The common luminance lift increases toward pink, up to 8 codes. A separate shadow lift peaks at 4 codes. The target used Windows Saturation +35, Warmth −23, Tint −5 and Sharpness +82. |
| RGB10 output | Packing is R[29:20], G[19:10], B[9:0]. The enabled core takes the upper eight bits of each channel and zero-fills the two low bits on output. Bypass preserves the entire input word. |

The classifier uses RGB8 and luminance-code differences. It marks a structural edge when an opposing luminance jump exceeds 24, the absolute center-to-surface residual exceeds 12, or the near RGB distance exceeds 32. Among the other samples, flat regions require an outer luminance range of at most 10, a near color distance of at most 12 and an absolute residual of at most 4. The remaining samples use the textured blend. Every pixel uses the same tests regardless of frame, position or subject.

The color finish reduces the base chroma boost from 16/64 to 12/64 and the warm-shadow boost from one half to three eighths of its local control value. It lifts luminance 64 by 28 codes before the color-dependent corrections and retains a 32-code lift at luminance 96. Limited color-difference corrections handle green casts and warm midtones. The directed gray-ramp test checks both endpoints and every intermediate neutral code.

The top defaults to `G_MAX_WIDTH=3840`, `G_MAX_HEIGHT=2160` and `DATA_WIDTH=32`. Supply `dimensions[31:16]=height`, `dimensions[15:0]=width`, TUSER at the first pixel and TLAST at every line end. A zero or oversized dimension bypasses the frame. Assert active-low synchronous reset before sending a complete frame. The source must hold its word and sidebands while stalled. Dimensions and enable are synchronous controls.

At width 3840 the shared history stores **12 RGB888 lines, or 135 KiB**. The earlier cascade stored 24 lines, or 270 KiB. These figures count line storage only. The two arithmetic lanes and the registers that align their outputs also use device resources. The engine can accept one interior pixel per clock. Right and bottom border replication and frame draining introduce stalls. For synthesis, compile the `rtl/` entries of `sim/sources.txt` in order into the same VHDL library. The `ram_style` attribute is a Vivado inference hint.

See the [board build and shared RTL guide](document/KV260.md) for the opt-in VFP build and existing control registers.

## Verification results

The three Designer6 appearance targets are generated renderings. The pixel-exact acceptance check is against the independent integer model of the RTL. For the appearance comparison, RGB mean absolute error (MAE) is on the 0–255 scale. PSNR is in dB.

| Image | Input MAE | Previous RTL MAE | Revised RTL MAE | Input PSNR | Previous RTL PSNR | Revised RTL PSNR |
|---|---:|---:|---:|---:|---:|---:|
| PIC4 | 31.009 | 17.127 | 16.688 | 16.326 | 19.901 | 20.170 |
| PIC5 | 20.451 | 10.596 | 10.382 | 19.634 | 23.410 | 23.749 |
| PIC6 | 16.225 | 13.499 | 12.057 | 21.448 | 23.106 | 23.600 |

![IMX477 input, previous RTL, revised RTL, and Designer6 target for PIC4, PIC5 and PIC6](results/Designer6_comparison.jpg)

The PNGs under `results/` preserve the full-resolution RTL captures. PIC5 has the lowest average error. PIC6 shows the largest improvement. In the PIC6 fleece crop (x 495–844, y 855–1039), RGB MAE drops from 16.44 to 10.20. In the forehead crop (x 860–1144, y 203–297), it drops from 8.81 to 7.16. PIC4 has more visible beard texture, but the target's fine beard strokes remain much stronger. The eye crop (x 445–1099, y 325–499) is a local exception where MAE rises from 15.11 to 15.38. These crops are used only to evaluate results.

| RTL or integration check | Result |
|---|---|
| NVC 1.23.1, individual 2048 × 1152 camera frames | PIC4, PIC5 and PIC6 each produced 2,359,296 pixels, 1 SOF and 1,152 EOL. All 7,077,888 pixels matched the independent model under backpressure. |
| Source fidelity | For PIC4, PIC5 and PIC6, the maximum VHDL decoder difference from Pillow was 3 levels; mean absolute channel differences were 0.02645, 0.02772 and 0.02647. |
| GHDL 5.0.1 board-wrapper regression | 13 frames and 4,327 accepted transfers. The continuous and stalled streams matched exactly, including full-precision bypass. The stressed run held output data and sidebands across 4,374 blocked cycles. |
| Surface equivalence | Seven configurations, 84 frames and 22,728 accepted pixels matched the earlier surface pass cycle by cycle. The test exercised 20,857 stalled output cycles. |
| Adaptive tone | 77,824 directed pixels matched the model, including chromatic edges and both signs of the detail residual. The neutral response was monotone from code 0 through 255. |
| Shared window | Five frame sizes exercised all 169 offsets in a radius-6 square and four luminance taps under stalls. |
| Boundary cases | Reset during an active frame, changing dimensions and enable, repeated frames after unrelated inputs, 1×1, single-column and single-row frames passed. |
| GHDL synthesis front end | The standalone width 3840 and packaged maximum width 4096 configurations each inferred four 72-bit RAM banks. Logical line storage is 135 KiB and 144 KiB, respectively. A small synthesized netlist matched every behavioral RGB10 transfer under stalls, including a maximum-width frame. |
| Packaged VFP | GHDL elaborated the board IP and ran its AXI-Lite and dual-VDMA testbench with the Flatten3 package. See [board validation](document/KV260.md). |
| 3840 × 2160 active video | The testbench decoded a 3840 × 2160 JPEG made by bilinearly resizing PIC6. All 8,294,400 filtered pixels, including the borders, matched the independent model. The sink observed 1 SOF and 2,160 EOL. |

Vivado 2022.1 post-route timing, device utilization, live camera behavior and output frame rate require a board build and hardware measurement. The Windows Questa scripts are supplied; the recorded runs used NVC and GHDL.
