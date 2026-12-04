# Filter_Num_11 — Vector-Style Matte Flat-Band Quantization

Filter_Num_11 processes a live RGB10 AXI4-Stream raster using integer SystemVerilog. It implements two portrait grades and a chart grade for Appendix A.4 of the *KV260 Color Processing Filter Guide*. The portrait mapper uses camera colors, spatial detail and exposure estimates computed from the current frame.

## Blue balance against the A.4 references

At each pixel, relative blue is **B − (R + G)/2** in 8-bit channel units. The blue error is the RTL value minus the reference value. A positive error identifies pixels rendered too blue for the artwork at that location. Negative errors elsewhere can cancel it when averaging a whole portrait. For example, the previous ten-portrait mean signed error was −0.127, while a 96 × 96 crop on PIC5 had a mean error of +7.067 and one on PIC7 had +6.039. The correction targets the localized errors while retaining the reference colors in the rest of the scene.

Mean excess blue averages the positive part of the blue error over every pixel in the indicated group. The masks are fixed using only the reference JPEG. “Neutral” means channel span at most 12 and brightness 32–223. “Warm” requires R > G > B, R − G between 5 and 65, G − B at most 55 and brightness 40–225. “Cool” requires B − R ≥ 8 and B − G ≥ 4. Brightness for these masks is the integer part of (R + 2G + B)/4.

| Reference colors | Pixel count | Mean absolute blue error, previous → revised | Mean excess blue, previous → revised |
| --- | ---: | ---: | ---: |
| All portrait pixels | 23,592,960 | 1.774 → 1.640 | 0.824 → 0.731 |
| Neutral midtones | 13,226,845 | 0.852 → 0.795 | 0.361 → 0.315 |
| Warm colors | 7,322,705 | 3.300 → 3.026 | 1.592 → 1.411 |
| Cool colors | 1,040,302 | 2.828 → 2.661 | 0.847 → 0.742 |

The mean signed error across all portraits shifts from −0.127 to −0.177. This small change toward yellow in the global mean occurs alongside lower absolute and positive blue errors. The masks and crop coordinates are used only for scoring.

The following 96 × 96 regions were selected from the previous capture. Coordinates specify the top-left pixel in the original 2048 × 1152 raster. Each mean includes only reference pixels that pass the indicated color mask.

| Crop and mask | Top-left (x, y) | Measured pixels | Previous signed blue error | Revised signed blue error |
| --- | --- | ---: | ---: | ---: |
| PIC5, warm | (800, 288) | 6,596 | +7.067 | +5.153 |
| PIC6, neutral | (384, 736) | 8,758 | +3.063 | +1.889 |
| PIC7, warm | (800, 768) | 8,169 | +6.039 | +4.506 |

[Portrait crop comparison](results/comparison_preview.png) · [Full per-image blue measurements](results/blue_comparison.csv) · [Measurement code](calibration/compare_blue.py)

## Measured RGB agreement

Each comparison uses all 2,359,296 pixels in a 2048 × 1152 capture. An exact pixel matches all three decoded reference channels. RGB MAE is the mean absolute channel error on the 0–255 scale. All previous measurements below use commit `a23fcc5`. [Previous RTL captures and scorecard](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/a23fcc553aaa8e1e7c67d26a1d0062f4c1fbed2a/KV260/simulation_filters/Filter_Num_11/results)

| Image | Previous exact RGB | Revised exact RGB | Previous MAE | Revised MAE |
| --- | ---: | ---: | ---: | ---: |
| PIC1 | 64.121% | 64.486% | 1.6067 | 1.5240 |
| PIC2 | 35.895% | 35.942% | 3.4798 | 3.4362 |
| PIC3 | 29.639% | 29.791% | 4.1092 | 3.9785 |
| PIC4 | 33.163% | 33.221% | 5.0554 | 4.9607 |
| PIC5 | 47.641% | 47.416% | 3.8177 | 3.7581 |
| PIC6 | 28.657% | 28.647% | 4.8734 | 4.7911 |
| PIC7 | 36.828% | 36.736% | 3.9361 | 3.8299 |
| PIC8 | 31.434% | 31.642% | 5.0933 | 4.9511 |
| PIC9 | 38.030% | 38.159% | 3.1304 | 3.0645 |
| PIC10 | 14.142% | 14.304% | 7.0548 | 6.8573 |
| PIC11 | 100.000% | 100.000% | 0.0000 | 0.0000 |
| PIC12 | 100.000% | 100.000% | 0.0000 | 0.0000 |
| ALL | 46.629% | 46.695% | 3.5131 | 3.4293 |

Across the ten portraits, exact RGB agreement changed from 35.955% to 36.034% and mean absolute channel error from 4.2157 to 4.1151. All ten portraits have lower RGB MAE. Mean luma SSIM rose from 0.89499 to 0.89767, with an increase in every portrait. This measure uses 4 × 4 block-averaged luma and 7 × 7 comparison windows. Seven improve in exact RGB agreement. PIC5, PIC6 and PIC7 lose 0.225, 0.009 and 0.092 percentage points respectively. Across all twelve images, 13,220,183 of 28,311,552 RGB triples match the references. [Full-resolution captures](results/) · [Exact counts, RMSE, PSNR and maximum channel error](results/comparison.csv)

The supplied portrait pairs were used in calibration. PIC1 is the only low-key pair and its target is an enlarged model-generated portrait. PIC2–PIC10 have enlarged panels from a model-generated contact sheet as their targets. Facial features, texture and silhouettes can differ from the input photos.

A three-fold test measured transfer to unseen portraits using PIC2–PIC10. Each fold trained on six complete images and held out three. The test used 35,000 base samples per training image, 247,500 previous or 381,944 revised refinement samples per training image, and 20,000 test locations per held-out image. Across 180,000 locations, exact RGB agreement changed from 1.0333% to 1.0422%, RGB MAE from 25.7235 to 25.9381, mean excess blue from 5.4914 to 5.4940, and mean absolute blue error from 11.1363 to 11.3659. These scores measure the mapper before spatial cleanup. The lower errors on the ten supplied RTL captures did not carry over to this held-out set. PIC1 provides no independent low-key test image.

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
6. `matte_portrait_vote` compares nine palette values in a dense 3 × 3 window. If a value occurs at least four times, the most frequent one wins. A tie favors the center, then an axial neighbor, then a corner. Within one class the first in raster order wins. With fewer than four votes, each row selects its median-brightness RGB, then the middle of the three row results wins by brightness. Brightness is R + 2G + B. This vote runs in both portrait profiles, including with `JPEG_BLOCKS=0`.

The blue adjustment is encoded in the portrait decision ROMs and their RGB palette. A pixel can move toward warmer or cooler colors depending on its measured neighborhood and exposure. The chart profile keeps its own palette and cleanup. The RGB stream and frame-level profile remain the inputs used in live operation.

### Fitting the palette and decision tables

PIC1 supplies 360,000 source/reference locations for the base fit and 2.09 million for refinement. Each general portrait contributes 100,000 base locations and 1.25 million refinement locations. Weighted K-means++ preserves frequent target colors as fixed centers and requests 96 low-key clusters and 192 general clusters. Regression trees partition the live source measurements using both target RGB error and cluster membership. The low-key tree allows up to 3,072 leaves and requires at least 32 samples per base leaf. The general tree allows up to 6,144 leaves with a minimum of 45. Calibration perturbs the broad color context and lighting for a subset of general-grade base samples. Each qualifying base region receives up to three further color decisions. Their fitting criteria are described below.

Calibration evaluates a second decision tree inside each eligible base region. Along with RGB and the frequent palette colors, its split objective includes four times the target’s blue-opponent coordinate, 4 × [B − (R + G)/2]. Offline training accepts that tree only when it reduces the region’s mean excess blue by more than 0.01 and absolute blue error by more than 0.02. The fitted change in RGB MAE must stay below +0.02 and the loss in exact agreement must stay within 0.2 percentage points.

At a terminal with at least 32 calibration samples and an absolute signed blue error of at least two codes, fitting evaluates bounded RGB adjustments. The candidate score balances RGB MAE, absolute blue error and exact-match frequency. A candidate must reduce the magnitude of the local signed bias by at least 1%, preserve or improve the fitted RGB MAE, and retain exact agreement within four percentage points. The profile applies the full fitted warming offset to an excessively blue terminal. When a fitted offset would increase blue relative to red and green, the calibration halves each channel offset and rounds its magnitude toward zero. These thresholds apply during calibration. The RTL evaluates the calibrated decisions and reads the final RGB value on each accepted pixel.

The three registered decision ROMs contain 8,851, 14,839 and 19,867 words. Their shared color ROM contains 16,279 RGB triples. The low-key profile can emit 3,094 colors and the general profile 14,051. Of the 23,592,960 decoded portrait reference pixels, 19,501,380 (82.66%) have a color represented in the applicable profile. Exact agreement also requires selecting that color at the correct position. A clean calibration run reproduced the generated SystemVerilog and all four ROM files byte for byte.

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

With default parameters, PIC11 and PIC12 each match all 2,359,296 decoded reference pixels. Their native-mode captures reproduce the previous verified native masters. One host JPEG encoding of each native capture reproduces the corresponding reference file byte for byte (439,180 bytes for PIC11 and 730,566 for PIC12). Their fast-mode captures also reproduce the previous fast-mode results. In both native and fast modes, full-resolution portrait captures of PIC1 and PIC10 are byte-identical to their revised default captures.

## Verification and synthesis

Verilator 5.49 simulated each of the twelve 2048 × 1152 images with deterministic input bubbles and output stalls, and again with continuous transfers. All 24 frames transferred 2,359,296 pixels. Each stalled capture matched its continuous counterpart byte for byte. The testbench checked SOF, EOL, pixel counts, and output stability during backpressure. Each portrait capture also matched an independent implementation of the fitted decisions and cleanup. Strict reference comparison returned status 2 for each portrait with differing pixels and status 0 for the two exact chart images.

The standalone JPEG transform test checks aligned and partial 8 × 8 blocks.

```sh
python tb/check_jpeg_q100.py
```

A synthetic 3840 × 2160 portrait with `JPEG_BLOCKS=0` matched an independent model at all 8,294,400 pixels. Continuous streaming took 8,425,317 clocks. With stalls, it took 11,916,689 clocks, including 2,762,829 cycles holding output for the receiver. A mixed-profile suite checked 342,972 transfers across five frame geometries and three traffic schedules per geometry, including midframe reset and output stalls of up to 237 clocks.

Yosys 0.52 mapped the complete `axis_vector_matte` top to UltraScale+ primitives and passed the structural check. The 2048 × 1152 default build with `JPEG_BLOCKS=1` used the resources below. The block RAM totals are equivalent to 126.5 RAMB36E2 blocks.

| Estimated logic cells | Flip-flops | DSP48E2 | RAMB36E2 | RAMB18E2 | URAM288 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 47,703 | 20,070 | 82 | 79 | 95 | 11 |

To reproduce the default UltraScale+ mapping from the filter directory, run the following command.

```sh
yosys -p 'read_verilog -sv -Irtl rtl/*.sv; synth_xilinx -family xcup -top axis_vector_matte -noiopad -noclkbuf; check -assert; stat -tech xilinx'
```

Clock frequency, timing closure and sustained live-camera frame rate on the physical KV260 require Vivado implementation and board measurements.
