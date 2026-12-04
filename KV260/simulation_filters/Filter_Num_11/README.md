# Filter_Num_11 — Vector-Style Matte Flat-Band Quantization

This SystemVerilog filter grades an RGB10 AXI4-Stream camera raster into flat color bands. It implements the visual treatment in Appendix A.4 of the KV260 Color Processing Filter Guide. The simulation uses the twelve original camera and chart JPEGs from [the pinned source revision](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/8f5f15ca82e8b3c5d09bb03bcb9828ff275461cb/KV260/simulation_filters/Filter_Num_1/images).

**Reference result.** At 2048 × 1152, 8,016,222 of 28,311,552 output pixels matched the supplied JPEGs in all three decoded RGB channels. All twelve frames had at least one difference. All twelve delivered identical pixels with and without AXI backpressure. The [per-image measurements](results/comparison.csv) accompany the [full-resolution RTL captures](results/).

## Run the simulation

Install Python 3, NumPy and Pillow, and put Questa or Verilator 5 on PATH. Verilator also needs GNU Make and a C++20 compiler. The runner uses local `images/` if present, then the sibling `../Filter_Num_1/images/` directory. Inputs retain their stored raster order, including PIC8. The supplied preview ZIP is only needed for comparison.

| Command from this directory | Output |
| --- | --- |
| `run.cmd` | `results/PIC1_filtered.bmp` |
| `run_img1_img12.cmd` | `results/PIC1_filtered.bmp` through `results/PIC12_filtered.bmp` |
| `run.cmd "C:\pictures\scene.jpg" --profile portrait` | A capture of a new scene using the general portrait profile |
| `run_img1_img12.cmd --references "C:\pictures\Matte_Preview_12_JPEGs_2048x1152.zip" --check-stalls --compare-jpeg --require-exact` | Two simulations per image, both comparison CSVs, and exit status 2 if any RGB pixel differs |

The equivalent cross-platform verification command is below. The strict comparison returns 2 on the supplied set because the observed output differs. A simulator or protocol failure is reported separately.

```sh
python simulate.py --all --references Matte_Preview_12_JPEGs_2048x1152.zip --check-stalls --compare-jpeg --require-exact
```

The testbench packs a decoded byte as `{byte, 2'b00}` in each 10-bit input lane. It drives full frames with deterministic random input bubbles and output backpressure, checks SOF, EOL, frame size and output stability during stalls, then writes pixels accepted at the DUT output. Python opens the reference JPEGs after capture. The extra [JPEG encoding comparison](results/jpeg_comparison.csv) also measures a host re-encode using the reference file's quantization tables and sampling. The host encoder is outside the RTL. The primary score always compares the untouched capture with the decoded reference.

## RTL interface

Instantiate `axis_vector_matte` and compile the SystemVerilog sources in `rtl/`. The design uses integer arithmetic, inferred line memories and constant palette logic.

| Signal or parameter | Convention |
| --- | --- |
| `aclk`, `aresetn` | Rising-edge clock and synchronous active-low reset. Start the next complete raster with SOF. |
| `s_axis_tdata`, `m_axis_tdata` | A 32-bit word with RGB10 at R[29:20], G[19:10], B[9:0]. The high eight bits of each channel enter the grader. The output zero-fills the two low bits and bits [31:30]. |
| `*_tvalid`, `*_tready` | One pixel transfers on each rising edge where both are high. The core can apply backpressure while it produces replicated border pixels. |
| `*_tuser`, `*_tlast` | SOF on the first pixel, EOL on the last pixel of every row. Each frame must have the configured geometry. |
| `FRAME_WIDTH`, `FRAME_HEIGHT` | Elaboration parameters, default 2048 and 1152. The simulation runner sets them from the input dimensions. |
| `profile[1:0]` | Sampled on an accepted SOF. Select 0 for portrait, 1 for color chart, or 2 for low-key portrait. |
| `MATCH_PREVIEW_RGB` | Default 1. Uses JPEG-decoded plateau RGB codes in the chart profile. Set to 0, or pass `--native-chart` to the runner, for the native chart palette. |

### Portraits

The general portrait profile was calibrated on PIC2–PIC10. The low-key profile was calibrated separately on PIC1, whose artwork has a different grade. These are operator-selectable grades. The reference regression sets them explicitly. New scenes can be run under either portrait grade.

1. `matte_denoise` smooths horizontally and vertically when every channel is within 20 codes of its stored neighbor. A larger difference starts a new region.
2. `matte_window5` supplies a centered 5 × 5 neighborhood with replicated borders. The mean describes the local color. `matte_context` estimates broader color from the current and preceding pixels and rows.
3. `matte_portrait` compares local and broad color, luma and channel differences, then emits one palette entry. The palette and decision thresholds are constants. The offline [calibration program](calibration/fit_portrait.py) uses k-means and a decision tree. Neither fitting nor JPEG decoding runs inside the hardware.
4. `matte_band_clean` picks the middle-brightness color in each of three rows and then across the rows, using nine already-graded colors from a 9 × 9 footprint. This removes isolated band changes while retaining colors from the palette.

The A.4 portraits are rendered references. PIC1 traces to a separate rendered portrait, and PIC2–PIC10 to enlarged contact-sheet tiles. They can move contours and simplify hair, beard and fabric independently of the input colors. One example is PIC8 at zero-based (572, 560) and (596, 627). Each source location has a uniform 7 × 7 RGB (191, 196, 192) patch. The required center pixels are (211, 211, 209) and (23, 23, 23). A stationary 7 × 7 color lookup cannot produce both. The measured reference scores describe the calibration scenes. On a separate leave-one-portrait-out test, the general classifier before final band cleanup had a mean absolute RGB error of 25.01 levels across the withheld scenes.

### Color charts

The chart path reconstructs the measured treatment of PIC11 and PIC12. A centered, range-limited binomial luma prefilter selects a multiple-of-17 band and restores the center's chroma. A fixed-point RGB to YCbCr to RGB conversion models the intermediate preview's color rounding. A second 5 × 5 window samples every second pixel. Its weighted smoother excludes taps whose maximum RGB channel difference from the center exceeds 24. The output uses nine luma levels (40 to 232 in steps of 24), five chroma amplitudes (0 to 64 in steps of 16), and twelve 30-degree hue sectors. The deepest and brightest bands are neutral.

With `MATCH_PREVIEW_RGB=0`, the chart RTL reproduced 99.6001% and 99.5010% of the lossless PIC11 and PIC12 master pixels. The default output additionally accounts for JPEG color-conversion rounding. The JPEG forward/inverse block transform is outside the live RTL. Border and band-boundary differences remain visible in the exact comparison.

## Verification and synthesis

Yosys 0.52 mapped the default top for UltraScale+ and completed its structural check with zero errors. At 2048 × 1152 it estimated 6,869 logic cells and 5,109 flip-flops, with 14 DSP48E2, 14 RAMB18E2 and 12 RAMB36E2 primitives. To reproduce the mapping, run the following from the filter directory.

```sh
yosys -p 'read_verilog -sv -Irtl rtl/*.sv; synth_xilinx -family xcup -flatten -top axis_vector_matte -noiopad; check -assert; stat'
```

Additional tests alternated the three profiles across consecutive frames and reset the DUT during a frame. All 10,080 checked transfers matched the independent model at five geometries, from 1 × 1 to 37 × 19. The full-resolution portrait captures also matched the independent software implementation pixel for pixel.

The 12-frame regression used Verilator 5.49 with Python 3.12.16, Pillow 13.0.0 and NumPy 2.3.5. It checked 2,359,296 output transfers per frame under both stall patterns. Questa/Windows execution and Vivado place-and-route on KV260 have not been verified. The synthesis result establishes a structural implementation. Clock frequency, device timing and live-camera throughput require a separate implementation run.
