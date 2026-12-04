# Filter_Num_11 — Vector-Style Matte Flat-Band Quantization

This SystemVerilog filter grades an RGB10 AXI4-Stream camera raster into flat color bands. It implements the visual treatment in Appendix A.4 of the KV260 Color Processing Filter Guide. The simulation uses the twelve original camera and chart JPEGs from [the pinned source revision](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/8f5f15ca82e8b3c5d09bb03bcb9828ff275461cb/KV260/simulation_filters/Filter_Num_1/images).

**Reference result.** At 2048 × 1152, 10,900,971 of 28,311,552 output pixels matched all three decoded A.4 RGB channels (38.5036%). The [previous revision](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/45f1cfbab36676238ea3370713fb295b8699210b/KV260/simulation_filters/Filter_Num_11) matched 8,016,222 pixels (28.3143%). Every picture improved in both exact matches and mean absolute RGB error. Each still has at least one mismatch. All twelve captures were identical with and without AXI backpressure.

| Image | Previous exact RGB | Revised exact RGB | Revised mean absolute error, 0–255 |
| --- | ---: | ---: | ---: |
| PIC1 | 40.791% | 52.968% | 4.6058 |
| PIC2 | 16.246% | 24.045% | 8.0012 |
| PIC3 | 7.843% | 18.944% | 9.2329 |
| PIC4 | 18.759% | 26.018% | 9.1831 |
| PIC5 | 18.895% | 41.490% | 7.0185 |
| PIC6 | 5.635% | 20.993% | 10.8163 |
| PIC7 | 21.213% | 29.899% | 9.0400 |
| PIC8 | 11.659% | 18.908% | 11.2472 |
| PIC9 | 3.369% | 29.134% | 6.8187 |
| PIC10 | 3.377% | 7.582% | 15.0236 |
| PIC11 | 96.998% | 97.068% | 0.0548 |
| PIC12 | 94.987% | 94.994% | 0.0852 |

[Full-resolution RTL captures](results/) · [Exact counts, RMSE, PSNR and maximum per-channel error](results/comparison.csv)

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
3. `matte_portrait` compares local and broad RGB values, channel differences and luma. A registered decision tree selects an index into a constant RGB palette. Its register shares the existing chart pipeline alignment cycle.
4. `matte_band_clean` picks the middle-brightness color in each of three rows and then across the rows, using nine already-graded colors from a 9 × 9 footprint. This removes isolated band changes while retaining colors from the palette.

#### K-means++ calibration

The [calibration program](calibration/fit_portrait.py) learns from aligned source and target pixels. For PIC1 it samples 140,000 pixels and requests 96 target clusters. For PIC2–PIC10 it samples 100,000 pixels per image and requests 192 clusters. Three fifths of the requested centers are seeded with the most frequent decoded target RGB values and held fixed. Weighted k-means++ initializes the remaining centers and weighted Lloyd iterations refine them. Each free center then takes an observed color from its cluster.

The fitted cluster labels train a classifier on the camera's local and broad color features. Each leaf chooses an observed RGB representative that balances average channel error and exact matches. A cluster label can cover several leaf representatives. This build uses 244 distinct low-key representatives and 1,193 general representatives, with 1,421 distinct RGB entries in the combined palette. Calibration runs offline. The synthesizable filter uses only the incoming raster and the selected grade.

To regenerate the checked-in portrait RTL, install NumPy, SciPy, Pillow, scikit-learn and threadpoolctl, and run the following from this directory. The verified environment used scikit-learn 1.8.0 and SciPy 1.17.0.

```sh
python calibration/fit_portrait.py ../Filter_Num_1/images Matte_Preview_12_JPEGs_2048x1152.zip
```

The scores above measure the supplied calibration scenes. A separate experiment refit the general classifier nine times, withholding a whole portrait on each fold. Before final band cleanup, average channel error on those withheld scenes increased from 24.54 to 25.57 and exact RGB agreement fell from 2.24% to 1.18%. This experiment used 35,000 training samples per included scene and 20,000 test pixels from each withheld scene. PIC1 has just one low-key reference.

The rendered portrait references can change contours and suppress fine texture independently of input color. In PIC8, zero-based positions (593, 602) and (595, 604) present identical local and broad RGB values at each of the nine positions used by the final band cleanup. The target requires (115, 115, 115) at the first position and (43, 43, 43) at the second. Any deterministic clustering rule using those same features must give the same answer at both locations.

### Color charts

The chart path reconstructs the measured treatment of PIC11 and PIC12. A centered, range-limited binomial luma prefilter selects a multiple-of-17 band and restores the center's chroma. A fixed-point RGB to YCbCr to RGB conversion models the intermediate preview's color rounding. A second 5 × 5 window samples every second pixel. Its weighted smoother excludes taps whose maximum RGB channel difference from the center exceeds 24. The output uses nine luma levels (40 to 232 in steps of 24), five chroma amplitudes (0 to 64 in steps of 16), and twelve 30-degree hue sectors. The deepest and brightest bands are neutral. The [endpoint calibration](calibration/calibrate_chart_endpoints.py) compared symmetric near-black and near-white cutoffs. For samples with channel spread at most two, the revised chart path assigns luma at or below 10 to the darkest band, and luma at or above 245 to the brightest. These cutoffs improved both charts.

With `MATCH_PREVIEW_RGB=0`, the chart RTL reproduced 99.6709% and 99.5079% of the lossless PIC11 and PIC12 master pixels. The default output additionally accounts for JPEG color-conversion rounding. The JPEG forward/inverse block transform is outside the live RTL. Border and band-boundary differences remain visible in the exact comparison.

## Verification and synthesis

Yosys 0.52 mapped the default top for UltraScale+ and completed its structural check with zero errors. At 2048 × 1152 it estimated 12,213 logic cells and 6,425 flip-flops, with 14 DSP48E2, 17 RAMB18E2 and 12 RAMB36E2 primitives. To reproduce the mapping, run the following from the filter directory.

```sh
yosys -p 'read_verilog -sv -Irtl rtl/*.sv; synth_xilinx -family xcup -flatten -top axis_vector_matte -noiopad; check -assert; stat'
```

Additional tests alternated the three profiles across consecutive frames and reset the DUT during a frame. All 14,778 checked transfers matched the independent model at 1 × 1, 9 × 13 and 37 × 19. Directed backpressure held output READY low for up to 237 clock cycles. The full-resolution portrait captures also matched the independent software implementation pixel for pixel.

The 12-frame regression used Verilator 5.49 with Python 3.12.16, Pillow 13.0.0 and NumPy 2.3.5. It checked 2,359,296 output transfers per frame under both stall patterns. Questa/Windows execution and Vivado place-and-route on KV260 have not been verified. The synthesis result establishes a structural implementation. Clock frequency, device timing and live-camera throughput require a separate implementation run.
