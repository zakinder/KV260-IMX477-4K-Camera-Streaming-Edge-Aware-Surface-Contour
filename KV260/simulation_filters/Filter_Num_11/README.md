# Filter_Num_11 — Vector-Style Matte Flat-Band Quantization

Filter_Num_11 processes a live RGB10 AXI4-Stream raster using integer SystemVerilog. It implements two portrait grades and a chart grade for Appendix A.4 of the *KV260 Color Processing Filter Guide*. The portrait mapper uses camera colors, spatial detail and exposure estimates computed from the current frame.

## Measured reference agreement

**PIC11 and PIC12 match every decoded reference pixel.** Every portrait improved in exact RGB agreement and mean absolute channel error compared with commit `6958587`. At 2048 × 1152, 13,052,992 of 28,311,552 output pixels match all three decoded reference channels. The 15,258,560 differing pixels are in PIC1–PIC10. Mean absolute error (MAE) is measured in 8-bit channel values from 0 to 255. [Prior RTL captures and measurements](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/tree/6958587281775b4dedd849d0039bd6f16d2af203/KV260/simulation_filters/Filter_Num_11/results)

| Image | Previous exact RGB | Revised exact RGB | Previous MAE | Revised MAE |
| --- | ---: | ---: | ---: | ---: |
| PIC1 | 56.483% | 62.433% | 3.3729 | 2.0549 |
| PIC2 | 27.005% | 35.288% | 6.1405 | 3.6549 |
| PIC3 | 21.211% | 29.025% | 7.3078 | 4.3668 |
| PIC4 | 26.640% | 32.698% | 7.8225 | 5.3006 |
| PIC5 | 42.103% | 47.283% | 5.8738 | 3.9951 |
| PIC6 | 22.281% | 28.164% | 8.4163 | 5.0924 |
| PIC7 | 31.378% | 36.393% | 6.7017 | 4.1428 |
| PIC8 | 23.436% | 30.747% | 7.8715 | 5.3454 |
| PIC9 | 29.831% | 37.349% | 5.4203 | 3.2794 |
| PIC10 | 8.543% | 13.877% | 10.9092 | 7.4125 |
| PIC11 | 100.000% | 100.000% | 0.0000 | 0.0000 |
| PIC12 | 100.000% | 100.000% | 0.0000 | 0.0000 |
| ALL | 40.743% | 46.105% | 5.8197 | 3.7204 |

[Before, revised and reference images](results/comparison_preview.png) · [Full-resolution RTL captures](results/) · [Reference JPEGs](reference/) · [Per-image exact counts, RMSE, PSNR and largest channel error](results/comparison.csv)

Across the ten portraits, exact RGB agreement rose from 28.89% to 35.33% and MAE fell from 6.98 to 4.46. Mean luma structural similarity (SSIM) rose from 0.8017 to 0.8903 across these portraits, measured at 512 × 288 after 4 × 4 area averaging with a 7 × 7 SSIM window. PIC10 has the lowest exact agreement and the largest remaining MAE.

The portrait grades were calibrated on these ten input/reference pairs. The target for PIC1 is an enlarged model-generated chair portrait. The PIC2–PIC10 targets correspond to enlarged panels from a model-generated contact sheet. Texture, facial details and silhouettes can differ from the original camera raster. The low-key grade can emit 1,631 distinct RGB triples and the general grade 10,805. Across the ten portrait targets, 19,207,187 of 23,592,960 pixel colors (81.41%) exist in the applicable grade’s palette. Matching those colors also requires selecting the right one at each position.

A separate three-fold experiment tested the general grade on unseen portraits. Each fold withheld three of PIC2–PIC10 in their entirety and trained on the other six. Each included scene contributed 35,000 locations for the base tree and 110,000 for refinement. Each withheld scene contributed 20,000 test locations. Before final band cleanup, mean channel error **increased from 23.02 to 25.15** and exact agreement **fell from 1.36% to 0.93%** relative to the previous model fitted under the same protocol. The supplied-set gains therefore come with weaker measured accuracy on held-out scenes. PIC1 has a single low-key reference.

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
5. The final stage takes the median-brightness color across each row of five samples, then the median of those five row colors. Samples are three pixels apart, covering a 13 × 13 footprint. A central sample with the median brightness wins ties. This operation retains an actual palette RGB triple.

### Fitting the palette and decision tables

For the base fit, PIC1 contributes 140,000 original-resolution locations and each of PIC2–PIC10 contributes 100,000. Weighted K-means++ with frequent target colors held fixed requests 96 low-key and 192 general clusters. The regression trees optimize both RGB error and separation of the palette labels. The base leaf limits are 2,560 for low-key and 6,144 for general. The refinement fit samples a further 470,000 locations from PIC1 and 360,000 per general portrait. For populated leaves it learns up to three additional decisions using RGB error and the most frequent target colors in the leaf. The terminal color is an observed RGB value selected to balance channel error and exact pixel matches. [Calibration code](calibration/fit_portrait.py) · [Leaf refinement](calibration/portrait_refinement.py)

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

The default chart captures reproduced every decoded RGB pixel in both reference JPEGs. Native mode matched every RGB pixel of the lossless chart masters. Encoding those native captures once on the host reproduced all 439,180 bytes of the PIC11 reference JPEG and all 730,566 bytes of PIC12. The fast chart mode reproduced the preceding fast-mode captures byte for byte.

## Verification and synthesis

At 2048 × 1152, Verilator 5.49 delivered 2,359,296 pixels per image in both the stalled and continuous runs. The testbench checked frame and line markers, count and output stability during stalls. All 12 pairs of captures agreed byte for byte. The reference comparison used Python 3.12, NumPy and Pillow. A standalone test checks the quality-100 transform on aligned and partial 8 × 8 blocks.

```sh
python tb/check_jpeg_q100.py
```

An independent stream test sent six consecutive frames at each of five geometries using three stall schedules. It alternated portrait and chart profiles, changed the profile input between frame starts, reset the pipeline in flight and held output READY low for up to 237 cycles. All 342,972 transferred RGB words and their SOF/EOL markers matched the expected stream.

A separate 3840 × 2160 live-stream simulation rendered a synthetic input through the portrait profile with `JPEG_BLOCKS=0`. Every one of the 8,294,400 RGB pixels matched the independent software model. Each run produced one SOF and 2,160 EOL markers. Continuous input and output took 8,417,624 clock cycles. With source bubbles and sink backpressure the same image took 12,089,427 clock cycles.

The default 2048 × 1152 design, including the chart JPEG path, passed a whole-top Yosys 0.52 UltraScale+ synthesis and structural check. Mapping reported 44,728 estimated logic cells, 18,956 flip-flops, 82 DSP48E2s, 76 RAMB36E2s, 60 RAMB18E2s and 11 URAM288s. The 33 × 33 camera line history is filled by the stream in UltraRAM. The four fitted portrait tables are initialized block ROMs.

To reproduce the default synthesis from the filter directory, run the following command.

```sh
yosys -p 'read_verilog -sv -Irtl rtl/*.sv; synth_xilinx -family xcup -top axis_vector_matte -noiopad -noclkbuf; check -assert; stat -tech xilinx'
```

Clock frequency, timing closure and sustained live-camera frame rate on the physical KV260 require Vivado implementation and board measurements.
