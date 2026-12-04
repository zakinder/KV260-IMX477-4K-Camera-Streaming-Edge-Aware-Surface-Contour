# Filter_Num_11 — Vector-Style Matte Flat-Band Quantization

Filter_Num_11 processes a live RGB10 AXI4-Stream raster using integer SystemVerilog. It implements two portrait grades and a chart grade for Appendix A.4 of the *KV260 Color Processing Filter Guide*. The portrait mapper uses camera colors, spatial detail and exposure estimates computed from the current frame.

## Measured reference agreement

The comparison uses all 2,359,296 pixels in each 2048 × 1152 image. An exact pixel has the same red, green and blue values as the decoded reference JPEG. Mean absolute channel error (MAE) is measured on the 0–255 scale. The previous column uses commit `64659cb`. [Previous results](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/64659cb7487f3e64a22c2f01cf3002a4bc6e8eb9/KV260/simulation_filters/Filter_Num_11/results)

| Image | Previous exact RGB | Revised exact RGB | Previous MAE | Revised MAE |
| --- | ---: | ---: | ---: | ---: |
| PIC1 | 62.433% | 64.121% | 2.0549 | 1.6067 |
| PIC2 | 35.288% | 35.895% | 3.6549 | 3.4798 |
| PIC3 | 29.025% | 29.639% | 4.3668 | 4.1092 |
| PIC4 | 32.698% | 33.163% | 5.3006 | 5.0554 |
| PIC5 | 47.283% | 47.641% | 3.9951 | 3.8177 |
| PIC6 | 28.164% | 28.657% | 5.0924 | 4.8734 |
| PIC7 | 36.393% | 36.828% | 4.1428 | 3.9361 |
| PIC8 | 30.747% | 31.434% | 5.3454 | 5.0933 |
| PIC9 | 37.349% | 38.030% | 3.2794 | 3.1304 |
| PIC10 | 13.877% | 14.142% | 7.4125 | 7.0548 |
| PIC11 | 100.000% | 100.000% | 0.0000 | 0.0000 |
| PIC12 | 100.000% | 100.000% | 0.0000 | 0.0000 |
| ALL | 46.105% | 46.629% | 3.7204 | 3.5131 |

[Before, revised and reference images](results/comparison_preview.png) · [Full-resolution RTL captures](results/) · [Reference JPEGs](reference/) · [Exact counts, RMSE, PSNR and largest channel error](results/comparison.csv)

Among the ten portraits, exact RGB agreement changed from 35.33% to **35.96%** and MAE from 4.4645 to **4.2157**. Across all twelve images, 13,201,456 of 28,311,552 pixels match all three reference channels. All ten portraits improved on both measures. Mean portrait luma structural similarity (SSIM) changed from 0.8903 to 0.8950, measured at 512 × 288 after 4 × 4 area averaging with a 7 × 7 window.

PIC1 is calibrated to an enlarged model-generated chair portrait. The PIC2–PIC10 targets are enlarged panels from a model-generated contact sheet. They can differ from the original camera rasters at facial features, texture and silhouettes. The supplied portrait pairs contributed to the offline fits. PIC1 is the only available low-key pair.

A three-fold validation tested the general mapper on pictures excluded from its fit. Each fold trained on six of PIC2–PIC10 and held out the remaining three. Per training picture, both versions used 35,000 base samples. The previous and revised refinements used 110,000 and 247,500 samples respectively, in proportion to the release calibration budgets. On 20,000 locations per held-out picture, before either spatial cleanup stage, exact agreement increased from 0.9317% to 1.0333%, while mean channel error increased from 25.1477 to 25.7235. These measurements cover the nine general portrait references. New live scenes and the low-key profile have no independent reference measurement here.

## Run the simulation

From the repository root, fetch the published branch and enter the filter directory.

```sh
git fetch origin
git switch feature/filter-11-vector-matte
git pull --ff-only origin feature/filter-11-vector-matte
cd KV260/simulation_filters/Filter_Num_11
```

The twelve original camera and chart JPEGs are bundled in [images/](images/). The runner decodes those originals, streams the RGB pixels into the RTL, and writes the captured output to [results/](results/). It then compares the capture with the corresponding target JPEG in [reference/](reference/). The input set is byte-identical to the twelve JPEGs used for the reference measurements. PIC8 and PIC10 retain their stored raster order. A standalone copy of this filter includes everything needed for image data. Older checkouts can also read the originals from `../Filter_Num_1/images/`.

On Windows, open Command Prompt in this directory. Install NumPy and Pillow into your Python 3 environment. For example, use `python -m pip install numpy Pillow` if you start Python with `python`, or `py -3 -m pip install numpy Pillow` if you use the Python launcher. For Questa, the commands `vsim`, `vlog`, `vlib` and `vmap` must be on PATH. Verilator 5 also requires GNU Make and a C++20 compiler. The runner prints the input directory, output directory and selected simulator at startup.

Both Windows launchers create `transcript.log` next to `run_img1_img12.cmd`. Each run replaces the previous log. It contains startup diagnostics, compiler and simulator output, and the exit status. The window also displays live simulator output. Each frame reports the first completed row, every 64 rows, and the final row before the testbench checks the complete capture. If a run fails, open `Filter_Num_11\transcript.log` to see the error.

| Command from the filter directory | Result |
| --- | --- |
| `run.cmd` | Simulate PIC1 and write `results/PIC1_filtered.bmp` and its comparison CSV. |
| `run_img1_img12.cmd` | Simulate PIC1–PIC12 and write all twelve BMPs and `results/comparison.csv`. |
| `python simulate.py --all --check-stalls` | Run each fixture twice, require identical captures under stalls and continuous streaming, and report reference differences. |
| `python simulate.py --pic 11 12 --check-stalls --require-exact` | Require both chart captures to match their references at every RGB pixel. |
| `python simulate.py --pic 11 12 --native-chart --compare-jpeg --results native_results` | Capture native chart colors and compare one host JPEG encoding with each reference file. |
| `python simulate.py path/to/scene.jpg --profile portrait` | Process a new scene with the general portrait grade and save its BMP. |

Use `--references path/to/Matte_Preview_12_JPEGs_2048x1152.zip` to compare against the supplied archive. The switch also accepts a directory. Standalone or custom inputs require it for reference comparisons. For the complete twelve-image run, adding `--require-exact` returns status 2 because the portraits differ. With `--compare-jpeg`, the runner also writes a separate host re-encoding score. The primary RGB score uses the pixels captured at the RTL output. [Host JPEG re-encoding scores](results/jpeg_comparison.csv)

## AXI4-Stream interface

Instantiate `axis_vector_matte` and compile the SystemVerilog sources in `rtl/`. Add the four `rtl/matte_portrait_*.mem` files as memory initialization sources in the FPGA project. Three contain registered decision tables and the fourth holds RGB colors. The supplied runner resolves them automatically. For a custom simulation directory, define the string macro `MATTE_PORTRAIT_ROM_PREFIX` with the path to the files, including a trailing slash.

| Signal or parameter | Convention |
| --- | --- |
| `aclk`, `aresetn` | Rising-edge clock, synchronous active-low reset. Start the next full raster with SOF. |
| `s_axis_tdata`, `m_axis_tdata` | A 32-bit word with R[29:20], G[19:10], B[9:0]. The grader uses the upper eight bits of each input channel. The output zero-fills the bottom two channel bits and bits [31:30]. |
| `*_tvalid`, `*_tready` | Transfer on each rising edge where both are high. The source holds its data and sidebands while stalled. |
| `*_tuser`, `*_tlast` | SOF marks the first pixel of a frame and EOL the last pixel of each line. |
| `FRAME_WIDTH`, `FRAME_HEIGHT` | Elaboration parameters, default 2048 and 1152. The simulation runner derives them from the input dimensions. |
| `profile[1:0]` | Latched on an accepted SOF. Select 0 for general portrait, 1 for chart, or 2 for low-key portrait. The reference run assigns PIC1 to low-key and PIC11–PIC12 to chart. |
| `JPEG_BLOCKS` | Default 1. The chart profile processes eight-row stripes. Setting 0 or passing `--fast-chart` selects per-pixel chart color conversion with neutral endpoint correction. |
| `MATCH_PREVIEW_RGB` | Default 1. Models the final chart JPEG preview. Setting 0 or passing `--native-chart` emits the cleaned native chart palette. With `JPEG_BLOCKS=1`, the intermediate chart transform still runs. |

## Portrait algorithm

1. The denoiser first processes each row, then each column. It smooths neighboring colors when every RGB8 channel differs by at most 20.
2. A dense 5 × 5 mean supplies local color. Twenty-five samples at eight-pixel intervals cover a centered 33 × 33 neighborhood. The filter computes mean RGB, range-limited mean RGB, luma span, and horizontal and vertical luma changes. The range-limited mean substitutes the local mean for any sample differing from it by more than 24 in any channel. The window replicates border pixels. A separate running average supplies broader color context.
3. `matte_scene_exposure` estimates shadow and highlight RGB from completed scanlines. It samples the local RGB mean every eighth column. Each 64-column group supplies per-channel minima and maxima, and each line combines its group estimates. A running average gives recent rows more weight. The first row uses 128 for all six bounds. The next row starts with the completed first row’s estimates. Fourteen features describe the local guided RGB relative to these bounds, including channel differences and luma. Together with the spatial and broader color features, the mapper receives 45 integer measurements.
4. A calibrated tree selects a coarse color region. Up to three further feature comparisons within that region select the output palette color. All decisions and learned constants are in the RTL and its tables. The reference artwork is used offline for fitting and for host comparison after simulation.
5. `matte_band_clean` selects a median-brightness RGB triple across each row of five samples, then the median of the five row winners. The taps are three pixels apart and cover a 13 × 13 footprint. The center sample wins a median-brightness tie.
6. `matte_portrait_vote` compares all nine RGB values in a dense 3 × 3 neighborhood of the cleaned bands. If a color occurs at least four times, the most frequent color wins. A tied vote favors the center, then an axial neighbor, then a corner. Within one class the first in raster order wins. If every color has fewer than four votes, each row selects its median-brightness RGB and the middle of those three row results wins by brightness. Brightness is R + 2G + B. Every output is an RGB triple taken from the neighborhood. Five registered stages advance together under AXI backpressure. The portrait vote also runs with `JPEG_BLOCKS=0`.

### Fitting the palette and decision tables

PIC1 supplies 360,000 source/reference locations for the base fit and 1.4 million for refinement. Each general portrait contributes 100,000 base locations and 810,000 refinement locations. Weighted K-means++ preserves frequent target colors as fixed centers and requests 96 low-key clusters and 192 general clusters. Regression trees partition the live source measurements using both target RGB error and cluster membership. The low-key tree allows up to 3,072 leaves and requires at least 32 samples per base leaf. The general tree allows up to 6,144 leaves with a minimum of 45. Calibration perturbs the broad color context and lighting for a subset of general-grade base samples. Inside each populated region, up to three additional comparisons select a target color that balances absolute channel error and frequency of an exact match.

The three decision ROMs contain 8,759, 13,805 and 16,621 words. Their shared output palette contains 13,860 distinct RGB triples. The low-key grade can reach 2,787 colors and the general grade 11,892. Across the ten decoded portrait references, 19,454,509 of 23,592,960 pixels (82.46%) have a color in the applicable grade’s palette. Both cleanup stages select colors from their incoming neighborhoods, so exact agreement also depends on placing a reachable color at the correct location.

The references supply training labels during calibration. The live filter uses the input raster and the selected profile. [Calibration code](calibration/fit_portrait.py) · [Leaf refinement](calibration/portrait_refinement.py)

To regenerate the fitted RTL and tables, install NumPy, Pillow, SciPy, scikit-learn and threadpoolctl. From the filter directory, run the calibration command below.

```sh
python calibration/fit_portrait.py images reference
```

## Chart algorithm

A centered, range-limited binomial luma filter selects a multiple-of-17 band and restores the center pixel’s chroma. A quality-100, 4:4:4 JPEG round trip on eight-row stripes gives the intermediate guide RGB. A second 5 × 5 binomial window samples every other pixel, admitting samples within 24 RGB8 codes per channel of the center. The chart palette has nine luma levels from 40 to 232, five chroma amplitudes from 0 to 64, and twelve 30-degree hue sectors. Its darkest and brightest bands are neutral.

A centered, dense 5 × 5 window then counts neighboring native palette colors. A sample votes if all three guide channels differ by at most 20 from the center guide. For N admitted taps, A winner votes and C center-color votes, the winner replaces the center when 2A > N and 3C < N. The default path applies a final quality-100, 4:4:4 transform. Partial tiles replicate the right or bottom edge. [Independent chart model](calibration/chart_oracle.py)

```sh
python calibration/chart_oracle.py images/PIC11.jpg reference/PIC11_filtered.jpg
```

With default parameters, PIC11 and PIC12 each match all 2,359,296 decoded reference pixels. In native chart mode, their captures match the two lossless masters pixel-for-pixel. A single JPEG encoding of each native capture on the host reproduces the reference files byte-for-byte (439,180 bytes for PIC11 and 730,566 for PIC12). With `--fast-chart`, both BMP captures are byte-identical to the corresponding fast-mode captures from the previous revision.

## Verification and synthesis

Verilator 5.49 ran each of the twelve 2048 × 1152 sources once with deterministic source bubbles and sink backpressure and once with continuous transfers. All 24 frames delivered 2,359,296 pixels, and the two BMP captures for each image were byte-identical. The testbench checked SOF, EOL, output count, and output stability during stalls. Strict reference comparison returned exit status 2 for PIC1–PIC10 and 0 for PIC11 and PIC12. Independent decoding of each BMP reproduced the per-image counts in the comparison CSV.

The standalone JPEG transform test checks aligned and partial 8 × 8 blocks.

```sh
python tb/check_jpeg_q100.py
```

An independent mixed-profile test sent six successive frames at each of five geometries under three stall schedules. It switched among general, chart and low-key profiles at frame boundaries, varied the profile input between frame starts, reset in flight, and held output READY low for up to 237 cycles. All 342,972 output words and their SOF/EOL markers matched the independent expected stream.

At 3840 × 2160, a synthetic live input ran through the general portrait grade with `JPEG_BLOCKS=0`. The independent software model and the RTL agreed on all 8,294,400 RGB pixels. The continuous run took 8,425,317 clock cycles. With input bubbles and output backpressure it took 11,916,689 cycles, including 2,762,829 cycles holding a valid output while READY was low.

Yosys 0.52 mapped the complete `axis_vector_matte` top to UltraScale+ primitives and passed its structural check. These are synthesis estimates.

| Configuration | Estimated logic cells | Flip-flops | DSP48E2 | RAMB36E2 | RAMB18E2 | URAM288 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 2048 × 1152, `JPEG_BLOCKS=1` | 47,569 | 20,072 | 82 | 61 | 116 | 11 |

The combined block RAM count is equivalent to 119 RAMB36E2 blocks. The camera-sized 33 × 33 line history uses write-filled UltraRAM. The four portrait tables use initialized block ROMs.

To reproduce the default UltraScale+ mapping from the filter directory, run the following command.

```sh
yosys -p 'read_verilog -sv -Irtl rtl/*.sv; synth_xilinx -family xcup -top axis_vector_matte -noiopad -noclkbuf; check -assert; stat -tech xilinx'
```

Clock frequency, timing closure and sustained live-camera frame rate on the physical KV260 require Vivado implementation and board measurements.
