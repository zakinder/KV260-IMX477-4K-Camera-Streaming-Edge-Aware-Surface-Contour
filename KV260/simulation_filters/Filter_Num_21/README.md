# Designer10 Fusion for KV260

This VHDL-2008 project processes a camera RGB stream to approximate the Designer10 PIC1 artwork. The starting point is the bitmap in the **top-level** `KV260/simulation_filters/Filter_Num_3/results/PIC1_filtered.bmp` on `feature/filter-11-vector-matte`, commit `13bdb1adea58c0442a24efe8999ed7eb7507e465`. The project rebuilds that image from the decoded original and applies a fixed-point color correction and REV6 smoothing. Its image datapath reads only input pixels and stream markers. The testbench uses the two reference images to score the captured streams.

## Run on Windows with Questa

Open a terminal in the extracted project folder with Python 3.10+ and Questa's `vlib`, `vcom`, and `vsim` on PATH. Run the following.

```bat
py -3 -m pip install -r requirements.txt
run.cmd --sim questa
```

The default regression meters and replays the entire bundled PIC1 raster, then writes `results\PIC1_filtered.bmp` and `results\PIC1_score.json`. It checks the Filter 3 stream against the archived bitmap and checks every output pixel against the independent model. A difference in either check makes the command fail. Each run has its own directory and transcript under `build/`.

| Goal | Command from the project root |
| --- | --- |
| Run the lower-memory, one-pair configuration | `run.cmd --sim questa --smooth-pairs 1` |
| Quick portrait test with input gaps and output stalls | `run.cmd --sim questa --smoke` |
| Simulate another image | `run.cmd --sim questa --input path\to\PIC4.jpg` |
| Verify live metering across three distinct consecutive frames (GHDL) | `python sim/live/check_live.py` |
| Run native VHDL on Linux with NVC or GHDL | `python sim/run.py --sim nvc` or `python sim/run.py --sim ghdl` |
| Run GHDL synthesis followed by Verilator on Linux | `python sim/run.py --sim verilator` |
| Render the reference model without an HDL simulator | `python model/predict.py` |
| Recompute PIC1 comparison metrics after a default simulation | `python sim/compare_artwork.py` |

For a custom frame, `--input` uses Pillow's decoded RGB and sets the simulation width and height from the file. Use `--reference` if corresponding artwork exists. The default PIC1 input is the original project's VHDL JPEG decode of `images/PIC1.jpg`. Small IDCT or chroma conversion differences between JPEG readers change some input pixels. The supplied original JPEG, simulation-only decoder and verified RGB capture let you reproduce the upstream decode byte for byte. See [sim/jpeg/README.md](sim/jpeg/README.md).

## Signal path and modules

| Order | Block | Contribution |
| --- | --- | --- |
| 1 | `designer_filter_axis`, profile 3 | Meters exposure and white balance, smooths at several scales, applies tone and contour processing, and produces the original native-frame baseline. On the PIC1 fixture the meter's RGB gains are 253, 256, 303 in Q8. |
| 2 | `designer10_grade_axis` | Uses RGB differences and luminance to adjust neutral shadows and distinguish warm colors from yellow-green surfaces. Clips the corrected 8-bit channels and blends three parts correction with one part incoming color. Operates on the current pixel. |
| 3 | `rev6_rgb_range_filter` with `portrait_smooth_axis` | The default sequence is horizontal, vertical, horizontal, vertical. Each pass tests the two immediate neighbors. A neighbor contributes if every RGB channel differs by at most 16 codes from the center. A missing or rejected neighbor contributes the center instead. Output per channel is `(left + 2*center + right + 2) >> 2`, using an integer right shift. |
| 4 | `olo_base_pl_stage` | A handshaked register slice from Open Logic transports RGB, SOF and EOL together through output backpressure. |
| Top | `designer10_fusion_axis` | Connects the blocks, exposes the baseline observation tap, and packs the camera stream. |

The Filter 3 dependencies, in compile order, are `pic2_types`, `axis_window5`, `axis_surface_pass`, `axis_tone_contour`, `axis_contour_finish`, `pic2_filter_axis`, `axis_designer_view`, `axis_designer_grade`, `axis_designer_ink`, `axis_scene_exposure`, and `designer_filter_axis`. The external register slice also uses `olo_base_pkg_attribute`. The four `*.f` files list the 17 synthesizable VHDL source files. JPEG readers, testbenches and scoring utilities are simulation-only.

The Filter 3 implementation includes one change to upstream arithmetic. The vibrance stage can exceed 255 on saturated colors. The local version clips the channel before its RGB8 assignment. A solid-blue test exercised this case. Zero PIC1 channels triggered the guard. Source IDs, hashes and the regression are in [base_sources.json](base_sources.json). The imported REV6 core and Open Logic register files retain their upstream bytes. Their revisions and licensing information are in [the REV6 source note](rtl/rev6/ORIGIN.md) and [the Open Logic source note](rtl/external/open_logic/ORIGIN.md).

## Camera integration

The entity is `designer10_fusion_axis`. Use the stream clock `aclk`, active-low reset `aresetn`, and standard ready/valid handshakes. `TUSER` marks the first pixel of each frame. `TLAST` marks the final pixel of each line. Set `G_WIDTH` and `G_HEIGHT` to the active raster. Defaults are 2048 and 1152. `TDATA[29:20]`, `[19:10]`, and `[9:0]` carry R, G and B. The inherited algorithms use the upper eight bits of each component. The output places the 8-bit result in the upper bits of each 10-bit lane and sets its bottom two bits to zero.

Tie `s_axis_meter_only` low for continuous video. The first frame after reset uses unity channel gains. Subsequent frames use statistics from the previous completed frame. For an exactly repeatable still, send it once with this signal asserted at accepted SOF and replay it with the signal low. The meter-only frame produces no output. Honor `TREADY` during frame transitions. The `base_*` ports expose the intermediate ready/valid stream for comparison and may be left open in hardware. In a live-stream test, all 9,216 pixels across three distinct 64 × 48 frames matched the model. The test injected 1,150 source gaps and observed 3,160 output stalls. Each of the three frames distinguishes previous-frame metering from applying its own exposure gains. GHDL emitted a startup warning as the REV6 input settled during a delta cycle. The first accepted beat one clock later had fully defined RGB and markers. See [the live-mode record](results/native_three_frame_live.json).

The default `G_SMOOTH_PAIRS=2` is the smallest tested setting that improved all four reported full-image metrics over Filter 3. Set it to 1 to use half of the added line history. At width 2048 the REV6 filters logically store 106,548 bits per H/V pair, or 213,096 bits for two. This number excludes the original Filter 3 storage and does not predict physical RAM utilization. See [the tested settings](results/PIC1_smoothing_pair_sweep_vs_Designer10.csv).

To add the design to an existing Vivado project, enter `source {C:/path/to/Designer10_Fusion/add_sources.tcl}` in its Tcl console. The script imports the VHDL-2008 files into the current project's sources set. Instantiate the entity in the camera pipeline with the signal mapping above. For a standalone synthesis run, select it as the synthesis top. The Linux verification uses GHDL, NVC and Verilator. Questa and Vivado command paths are supplied for integration. KV260 place-and-route, resource utilization, camera throughput and board timing remain unmeasured.

## PIC1 results

Both the complete source-driven model and the integrated RTL use the same fixed parameters on every pixel. The parameters were chosen on this PIC1/reference pair. The published baseline and the target each contain 2,359,296 RGB pixels. All artwork scores use the full native raster in the original framing.

| Relative to Designer10 | Filter 3 | Integrated RTL |
| --- | ---: | ---: |
| Mean absolute error, RGB8 codes (lower is better) | 14.2980 | 10.9738 |
| PSNR, dB | 22.8114 | 24.3694 |
| Luminance SSIM | 0.91545 | 0.93398 |
| Strong-edge F1 | 0.84825 | 0.85093 |
| Exact RGB pixels | 24 | 239 |

The right wall's RGB error fell from 10.98 to 4.69 and the chair/lettering region from 13.84 to 9.65. The cheek became slightly too light and the cheek region's error rose from 8.60 to 10.02. The eye/brow region also gained luminance structural similarity while its RGB error increased. Rectangles and channel biases are recorded in [regional measurements](results/PIC1_regional_metrics_vs_Designer10.csv). The artistic advantage is measured on PIC1; transfer to other subjects or lighting needs paired references.

SSIM uses encoded BT.709 luminance, an 11×11 Gaussian with sigma 1.5, and valid windows. Contour F1 uses the sum of absolute horizontal and vertical Sobel responses on luminance, a threshold of 64 and a two-pixel matching radius. Exact RGB agreement counts only triples where all three channels match. Native VHDL simulation in NVC and GHDL synthesis followed by Verilator each captured the same 2,359,296 output pixels in 4,860,803 clocks including the metering pass and frame drain. Each also reproduced every RGB pixel of the published Filter 3 intermediate. The native and synthesized runs produced byte-identical output bitmaps. See [native full-frame evidence](results/native_full_frame.json). The artwork has an average residual of 10.97 RGB8 codes per channel.

## Why the spatial filter preserves strong boundaries

For one channel of a pass, let `a` and `b` be the two accepted neighbor values. Replace each rejected or out-of-bounds value with its center `c`. The unrounded result is a convex average `(a + 2c + b)/4`, so it lies between the smallest and largest of the three values. Since each accepted neighbor differs from the center by at most 16 codes in every channel, the one-pass result differs from the center by at most 8 codes. Rounding to the nearest integer preserves these inclusive integer bounds. A uniform patch is therefore a fixed point. At an ideal step between two uniform RGB regions whose colors differ by more than 16 in any channel, each cross-boundary neighbor fails the gate and the step is a fixed point too. The same two properties persist over the sequence of four passes by induction. More complex boundaries can move or soften, which is why the contour measurement is evaluated separately.

The integer grade specifies the signed shift and rounding used at every step. Its synthesized datapath was checked exhaustively over all 16,777,216 RGB8 inputs. The spatial oracle operates on image arrays, while the RTL uses line histories and ready/valid state. The testbench checks markers, pixel counts and stalled outputs. The full-frame simulation compares every base and output RGB triple with Python. Together these checks establish the reported implementation agreement on this fixture. See [grade verification](results/grade_equivalence.json) and [the synthesized full-frame record](results/synthesized_full_frame.json).
