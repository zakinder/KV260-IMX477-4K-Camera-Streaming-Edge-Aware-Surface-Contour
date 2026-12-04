# Filter_Num_11 — Vector-Style Matte Flat-Band Quantization

This synthesizable SystemVerilog filter maps an RGB10 AXI4-Stream raster to the flat color bands in Appendix A.4 of the *KV260 Color Processing Filter Guide*. Its portrait grades use the incoming RGB and surrounding pixels to select a palette color. Its chart grade models the color quantization and the 8 × 8 block transforms visible in the reference JPEGs.

## Reference agreement

**PIC11 and PIC12 are pixel-exact.** PIC1 through PIC10 still differ from their references. At 2048 × 1152, **11,534,890 of 28,311,552 pixels (40.7427%)** match the reference in all three decoded RGB channels. The previous branch revision matched 10,900,971 pixels (38.5036%). Mean absolute error per RGB8 channel went from 7.593953 to 5.819710. 16,776,662 pixels differ. All 12 files in `reference/` are byte-identical to their namesakes in `Matte_Preview_12_JPEGs_2048x1152.zip`. The original input JPEGs match the preceding revision. [Previous captures and scores](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/bc6ba9b4ff507f5c2cfb7d1cc8be3f1ec92642f6/KV260/simulation_filters/Filter_Num_11/results)

| Picture | Previous exact RGB | Revised exact RGB | Previous MAE | Revised MAE |
| --- | ---: | ---: | ---: | ---: |
| PIC1 | 52.968% | 56.483% | 4.6058 | 3.3729 |
| PIC2 | 24.045% | 27.005% | 8.0012 | 6.1405 |
| PIC3 | 18.944% | 21.211% | 9.2329 | 7.3078 |
| PIC4 | 26.018% | 26.640% | 9.1831 | 7.8225 |
| PIC5 | 41.490% | 42.103% | 7.0185 | 5.8738 |
| PIC6 | 20.993% | 22.281% | 10.8163 | 8.4163 |
| PIC7 | 29.899% | 31.378% | 9.0400 | 6.7017 |
| PIC8 | 18.908% | 23.436% | 11.2472 | 7.8715 |
| PIC9 | 29.134% | 29.831% | 6.8187 | 5.4203 |
| PIC10 | 7.582% | 8.543% | 15.0236 | 10.9092 |
| PIC11 | 97.068% | 100.000% | 0.0548 | 0.0000 |
| PIC12 | 94.994% | 100.000% | 0.0852 | 0.0000 |
| ALL | 38.504% | 40.743% | 7.5940 | 5.8197 |

[Before, revised and reference at the same coordinates](results/comparison_preview.png) · [Full-resolution RTL captures](results/) · [Reference JPEGs](reference/) · [Exact counts, RMSE, PSNR and largest channel errors](results/comparison.csv)

For the ten portraits, exact RGB agreement rose from 27.00% to 28.89% and mean RGB8 error fell from 9.10 to 6.98. The portrait grades were calibrated on these ten scenes. The source artwork for PIC1 is a model-generated 1672 × 941 chair portrait. For PIC2–PIC10, corresponding panels on a model-generated 1674 × 940 contact sheet are approximately 555 × 311 pixels each. Resizing this artwork recovers the target composition. The available files contain the illustrations and their exports, without an executable camera-to-illustration model. The smoothing, palette fit and spatial classification approximate the illustrated contours. A separate nine-fold experiment withheld a complete general portrait on each fold, fit on 35,000 original-resolution positions per remaining scene and tested 20,000 positions in the withheld scene. Before cleanup, mean absolute error fell from 25.57 for the previous feature set to 24.85 for the revised model. Exact RGB agreement rose from 1.18% to 1.53%. PIC1 has just one low-key reference.

At 512 × 288, mean luma structural similarity (SSIM) across the ten portrait captures rose from 0.7429 to 0.8017. Each value uses 4 × 4 area averaging from the original raster and a 7 × 7 SSIM window.

## Run the simulation

Install Python 3, NumPy and Pillow, and put Questa or Verilator 5 on PATH. Verilator also needs GNU Make and a C++20 compiler. From this directory, the runner reads numbered pictures from local `images/` if available, otherwise from `../Filter_Num_1/images/`. The bundled fixtures use their stored raster orientation, including PIC8 and PIC10. [Original JPEGs](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/8f5f15ca82e8b3c5d09bb03bcb9828ff275461cb/KV260/simulation_filters/Filter_Num_1/images)

```sh
python simulate.py --all --check-stalls --require-exact
```

The command runs each picture with backpressure and again with continuous input and output. It requires identical captures under the two timings, then compares each captured RGB triple with the corresponding pixel in `reference/PICn_filtered.jpg`. It writes all 12 BMPs and `results/comparison.csv`. On this revision the strict reference comparison exits with status 2. Omit `--require-exact` to report differences and return success after a completed simulation.

| Command | Result |
| --- | --- |
| `run.cmd` | Simulate PIC1, save its BMP and write its reference score. |
| `run_img1_img12.cmd` | Simulate all twelve pictures and save the captures and aggregate CSV. |
| `python simulate.py --pic 11 12 --check-stalls --require-exact` | Require both chart captures to match every reference RGB triple and verify their stall behavior. |
| `python simulate.py --pic 11 12 --native-chart --compare-jpeg --results native_results` | Capture native chart colors, then compare a single host JPEG encode against each supplied file. |
| `python simulate.py --pic 8 10` | Simulate and score the two named fixtures. |
| `python simulate.py path/to/scene.jpg --profile portrait` | Process a separate scene and write its BMP. |
| `python simulate.py --all --references path/to/Matte_Preview_12_JPEGs_2048x1152.zip` | Use the specified ZIP in place of the bundled reference directory. |

The `--references` option accepts a ZIP or a directory. Supply it explicitly for a standalone image or another input directory. `--compare-jpeg` also records a separate host re-encode in `jpeg_comparison.csv`. The primary comparison uses the unmodified pixels captured from the RTL. Encoding an already decoded chart a second time can change boundary pixels even when its first capture exactly matches the reference. [JPEG re-encoding scores](results/jpeg_comparison.csv)

## RTL interface

Instantiate `axis_vector_matte` and compile the SystemVerilog sources in `rtl/`. It uses integer arithmetic, line or stripe buffers, and constant palette logic.

| Signal or parameter | Convention |
| --- | --- |
| `aclk`, `aresetn` | Rising-edge clock and synchronous active-low reset. Start the next complete raster with SOF. |
| `s_axis_tdata`, `m_axis_tdata` | 32-bit words with RGB10 in R[29:20], G[19:10], B[9:0]. The grader uses the upper 8 bits per channel. Output bits [31:30] and the lower two bits of each channel are zero. |
| `*_tvalid`, `*_tready` | A pixel transfers when both are high on a rising edge. The source must hold its data and sidebands while stalled. |
| `*_tuser`, `*_tlast` | SOF marks the first pixel of a frame. EOL marks the last pixel of each row. Each frame must match the configured geometry. |
| `FRAME_WIDTH`, `FRAME_HEIGHT` | Elaboration parameters, default 2048 and 1152. The runner sets them from the input dimensions. |
| `profile[1:0]` | Sampled at accepted SOF. Select 0 for portrait, 1 for chart or 2 for low-key portrait. The regression assigns PIC1 to low-key and PIC11–PIC12 to chart. |
| `JPEG_BLOCKS` | Default 1. The chart path processes eight-row stripes in 8 × 8 blocks. Set to 0, or pass `--fast-chart`, for per-pixel chart preview conversion with neutral endpoint correction and no chart-label cleanup. |
| `MATCH_PREVIEW_RGB` | Default 1. Includes the final chart preview adjustment. Set to 0, or pass `--native-chart` to the runner, for the native chart palette. With `JPEG_BLOCKS=1` the intermediate transform still runs. |

### Portrait grades

1. A horizontal then vertical smoother blends a pixel when every channel lies within 20 RGB8 codes of the stored neighbor. A larger difference starts a new region.
2. A dense 5 × 5 mean establishes the local color. A centered 33 × 33 aperture samples a 5 × 5 grid at eight-pixel intervals. The hardware computes the grid's mean RGB, range-limited mean RGB, luma span and horizontal and vertical luma differences. The range-limited mean substitutes the local color at taps differing by more than 24 in any channel. Replicated edge pixels define the aperture at the frame borders.
3. A separate running average supplies broad color context. A registered decision tree combines the broad and local color features and the spatial measurements to select one RGB palette entry.
4. To smooth isolated color transitions, the filter takes the median-brightness color in each row of a 5 × 5 grid and then takes the median of those five colors. The samples are three pixels apart, covering 13 × 13 pixels. It preserves the selected RGB triple and favors the central sample when its brightness ties the median.

The offline calibration samples 140,000 full-resolution pixel positions from PIC1 and 100,000 from each of PIC2–PIC10. It seeds frequent target RGB triples as fixed centers and fits the remaining centers with weighted k-means++ and Lloyd refinement. Calibration requests 96 low-key clusters or 192 general clusters. A regression tree learns both the RGB and the cluster label from source features. Each leaf selects an observed target RGB representative using the tradeoff between channel error and exact RGB agreement. The fitted trees have 2,560 and 6,144 leaves, with 464 and 2,781 distinct leaf colors respectively. Their shared lookup contains 3,202 distinct leaf colors. The ten decoded portrait references contain 191,625 different RGB triples. Of their 23,592,960 pixels, 8,302,972 use triples absent from this palette. Fitting runs offline. At inference, the only image input is the AXI raster. [Calibration source](calibration/fit_portrait.py)

To regenerate the checked-in portrait RTL, install NumPy, Pillow, SciPy, scikit-learn and threadpoolctl and run the following from this directory.

```sh
python calibration/fit_portrait.py ../Filter_Num_1/images reference/
```

### Chart grade

A centered, range-limited binomial luma filter selects a multiple-of-17 band and restores the center's chroma. The intermediate preview undergoes RGB-to-YCbCr conversion, an 8 × 8 forward and inverse transform with unit quantization, and conversion back to RGB. A second 5 × 5 binomial window samples every other pixel and excludes taps whose RGB differs from its center by more than 24 in any channel. The smoothed result determines nine luma levels from 40 to 232, five chroma amplitudes from 0 to 64, and twelve 30-degree hue sectors. The darkest and brightest bands are neutral. A dense, centered 5 × 5 window then counts native palette labels. A neighbor votes only when the maximum channel difference between its decoded intermediate RGB and the center guide is at most 20. Let N be the number of admitted taps, A the winner’s count and C the center label’s count. Replace the center with the winner only if 2A > N and 3C < N. The block-transform path uses the native band boundaries throughout. [Independent NumPy chart implementation](calibration/chart_oracle.py)

With NumPy, SciPy and Pillow installed, the independent implementation can check a single chart directly.

```sh
python calibration/chart_oracle.py ../Filter_Num_1/images/PIC11.jpg reference/PIC11_filtered.jpg
```

In the default mode the output also passes through the final quality-100, 4:4:4 block transform. The transform units process up to eight rows at a time, replicate right and bottom edges on partial blocks and use backpressure during processing. Portraits bypass the chart transforms. With continuous input and no output stalls, PIC11 took 12,860,355 clock cycles and PIC12 took 12,828,067 for 2,359,296 pixels each.

In native mode, PIC11 and PIC12 matched every RGB pixel in the lossless source PNG masters. Encoding these native captures once on the host with Pillow and libjpeg-turbo 3.2.0 produced the exact supplied JPEG files, including headers and compressed data. The sizes were 439,180 bytes for PIC11 and 730,566 bytes for PIC12.

## Verification and synthesis

The 12-frame regression used Verilator 5.49, Python 3.12.16, NumPy 2.3.5 and Pillow 13.0.0. The testbench packs each decoded input byte as `{byte, 2'b00}` in an RGB10 lane, drives input bubbles and output stalls, and checks SOF, EOL, exact transfer counts and stable output during stalls. All 12 frames delivered 2,359,296 pixels in each of the two runs. The continuous and stalled captures agreed byte for byte for every frame.

A separate 3840 × 2160 synthetic portrait run with `--fast-chart` transferred 8,294,400 pixels in each direction. The continuous and stalled captures agreed with an independent RGB implementation at every pixel. The continuous run used 8,417,620 clocks (1.014856 clocks per pixel), and the seeded-stall run used 12,094,478 (1.458150 clocks per pixel). These counts include the testbench's final idle guard. A directed RGB10 test also exercised 1023 on each channel, varied the discarded low input bits and checked output padding and stability under stalls.

Additional mixed-profile tests checked 45,360 output transfers at six small geometries, including 1 × 1 and widths that end within a JPEG block. Directed backpressure held output READY low for up to 237 cycles. A standalone Verilator test checks the quality-100 transform at five geometries, including partial 8 × 8 blocks.

```sh
python tb/check_jpeg_q100.py
```

Yosys 0.52 mapped the default 2048 × 1152 top for UltraScale+ and completed its structural check with zero errors. The map estimated 42,948 logic cells and 16,606 flip-flops, with 82 DSP48E2, 27 RAMB18E2 and 84 RAMB36E2 primitives. The mapping preserves module hierarchy. Only the eight-row chart stripe buffer carries a block-RAM inference hint.

```sh
yosys -p 'read_verilog -sv -Irtl rtl/*.sv; synth_xilinx -family xcup -top axis_vector_matte -noiopad -noclkbuf; check -assert; stat -tech xilinx'
```

Vivado timing closure, live-camera throughput and physical KV260 operation remain unverified.
