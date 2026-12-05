# RGB K-means cluster engine

The hardware and testbench DUT is `rgb_stream`. It instantiates `rgb_image_balance` followed by `rgb_kmeans_cluster_engine`. The balance wrapper uses ten processing stages. Frames with a raised black pedestal can use a calibrated RGB transfer in parallel with stages 7–9 before the final bilateral smoothing. The engine compares each corrected pixel with its 30 programmed centroids. For still-image simulation, the runner loads one palette per photograph and writes the final image-balance and clustering outputs to separate 24-bit BMPs.

The current results include the [PIC1 comparison](reference/PIC1_balance_comparison.jpg) and the [PIC1–PIC7 and PIC10 contact sheet](reference/PIC1_PIC7_PIC10_balance_comparison.jpg).

## Run on Windows

Install Python, NumPy and Pillow (`py -3 -m pip install numpy "Pillow>=9.1"`). For a native mixed-language run, use Questa or a mixed-language ModelSim installation with `vsim`, `vlib`, `vlog` and `vcom` on PATH. Run these commands from this folder.

| Run | Command | Output |
| --- | --- | --- |
| PIC1, full size | `run.cmd` | `results/PIC1_image_balance.bmp` and `results/PIC1_filtered.bmp` |
| One other image | `run.cmd images\PIC4.JPG` | `results/PIC4_image_balance.bmp` and `results/PIC4_filtered.bmp` |
| All twelve, full size | `run_img1_img12.cmd` | 12 image-balance BMPs and 12 clustered BMPs in `results/` |
| All twelve, image balance only | `run_img1_img12.cmd --no-clustering` | 12 image-balance BMPs in `results/` |
| All twelve, clustering only | `run_img1_img12.cmd --no-image-balance` | 12 clustered BMPs in `results/` |
| All twelve, quick preview | `run_img1_img12.cmd --max-width 256` | `results/preview_256/` |

`G_SAVE_IMAGE_BALANCE : boolean := true` in `tb/tb_rgb_kmeans_cluster_engine.vhd` controls capture of `corrected_rgb`, the output of stage 10 immediately before K-means. Both files contain the same final frame. `PICn_filtered.bmp` is the clustering result when the classifier runs. With `--no-clustering`, the launcher runs the standalone SystemVerilog image-balance bench, checks its sixth frame against the reference, and writes only `PICn_image_balance.bmp`. Existing clustered BMPs are left in place. Set the generic to `false` for clustering only, or override it for a single run with `--no-image-balance` or `--image-balance`. A clustering-only run leaves previously saved balance BMPs in place. Both streams are checked in either mode.

Select one exact testbench raster with `--960x540`, `--1920x1080`, or `--2048x1152`.
Both CMD launchers forward these flags. The runner resizes the input before computing the
reference and running the RTL. Explicit sizes write BMPs and logs under
`results/<width>x<height>/`. With no size flag, the runner keeps the input dimensions
and the existing output location. The older `--max-width` preview option is separate.

```cmd
run.cmd --2048x1152
run_img1_img12.cmd --960x540
run_img1_img12.cmd --no-clustering --960x540
run_img1_img12.cmd --no-image-balance --960x540
```

Full-size output is 2048 × 1152 for the included photos. The testbench repeats each photo six times so that the automatic stages can measure successive frames and apply their gains. It captures frame six. This is a still-image test procedure. Live hardware accepts successive camera frames. Logs are in the output directory's `logs/` folder.

## Pixel path

| Stage | Processing module | Function and wrapper settings |
| --- | --- | --- |
| 01 | `rgb_black_level_pedestal_removal` | Remove a common dark offset and rescale. Measure the lower 1/1024 of each channel, link the channels to the lowest estimate and cap the offset at 64. The active estimate also selects the color profile at SOF. |
| 02 | `rgb_bad_pixel_correction_noise_reduction` | Clamp isolated outliers in a 3×3 window at threshold 40. Include a neighbor in the sigma mean when all three channel differences are ≤12. Blend at 8/16. |
| 03 | `rgb_colour_balance` | Estimate red and blue gains from near-gray pixels with a gray-world fallback. Green is the gain reference. |
| 04 | `rgb_colour_correction_colour_matrix` | Select the identity matrix. Sensor-specific crosstalk correction requires a measured matrix. |
| 05 | `rgb_exposure_balance_automatic_exposure_digital_gain` | Target center-weighted mean luma 110 and highlight level 235. Bound gain to 0.5–4×. |
| 06 | `rgb_contrast_balance_histogram` | Stretch using the frame histogram at 8/16 strength, minimum span 64, maximum stretch 3×. Its RGB output feeds both tone paths. |
| 07 | `rgb_gamma_tone_curve` | Apply the linked cartoon tone curve on the original path. |
| 08 | `rgb_local_contrast` | Adjust local contrast on a 16×8 grid on the original path. Detail 6, equalization 4, midpoint 128, adjustment limit 32. |
| 09 | `rgb_saturation_balance` | On the original path target saturation 45 with gains 0.75–1.5×, shadow-chroma taper and skin protection. The alternative reference grade replaces the combined output of stages 07–09. |
| 10 | `rgb_edge_preserving_smoothing` | Run three 3×3 bilateral passes, range shift 3. Send the ordinary bilateral RGB for reference-graded frames. On the original path, `GREEN_SURFACES` enables the existing local channel-order correction. |

Set `G_WIDTH` and `G_HEIGHT` to the active raster. The VHDL wrapper takes RGB888 from bits 9:2 of each incoming 10-bit channel. It presents corrected RGB in the same bit positions to the engine and on the diagnostic output `corrected_rgb`. Valid can pause between pixels. SOF accompanies the first valid pixel and EOL the last valid pixel of each line. Each stage forwards valid, SOF and EOL alongside its output pixel. The spatial filters replicate the image borders and drain the last row. EOF and raster coordinates are derived from the emitted stream after the last bilateral pass. Digital gains latch on a frame boundary.

## Reference color balance

PIC1's previous output lost weak color along the forehead and chin and drove the bright nose nearly white. Moving the calibration tap to the histogram-stage output preserves channel differences before the original tone curve, local contrast and shadow saturation act on them. The final three bilateral filters still smooth noise. The reference path takes their RGB directly so that warm chair and jacket colors in the approved BMP survive the surface correction.

`rgb_reference_grade.sv` uses 17 luminance knots and nine knots on each of the R−G and G−B axes. It interpolates four neighboring RGB residuals with integer weights, adds them to the source and saturates to RGB888. The 1,377 entries in `reference_balance.hex` occupy 4,131 bytes of coefficient data. The pipelined transfer accepts one pixel per clock and matches the 12-clock latency of stages 07–09. Those original stages continue to collect statistics on every frame.

At a valid input SOF, the active linked black pedestal selects the profile. An estimate ≥12 selects the calibrated path, ≤6 selects the original path, and intermediate estimates retain the last selection. The power-on selection is the original path. This is a scene statistic. A new scene with a similar pedestal can select the same grade. The selector uses neither a photo identifier nor pixel coordinates. Set `REFERENCE_BALANCE=0` on `rgb_image_balance` or `preprocess_raw` to use the original path throughout.

### Measured results

Verilator 5.38 ran six frames per photo at **960×540, 1920×1080 and 2048×1152**. All 24 captured sixth frames matched the fixed-point model byte for byte. PIC10 also matched the unmodified RTL pixel for pixel at each size. The baseline was commit `00df4be585f136745621e7f39cfd6a4c87367a88`. The target BMP is a separately rendered image. The calibration matches color and tone with a residual difference in fine detail and shadows.

| PIC1 measure at 2048×1152 | Previous RTL | Updated RTL | Approved BMP |
| --- | ---: | ---: | ---: |
| Mean absolute RGB error, codes per channel | 22.39 | 6.49 | 0 |
| Mean RGB error on tiles excluded from fitting | 22.51 | 6.91 | 0 |
| Near-gray pixels in marked forehead region | 26.4% | 0.0% | 0.0% |
| Near-gray pixels in marked chin region | 89.6% | 11.4% | 13.0% |
| Median luma in marked nose highlight | 222 | 159 | 159 |
| Near-gray pixels across the frame | 43.0% | 10.5% | 11.0% |

Near-gray means the largest and smallest RGB channels differ by at most six codes. The next table measures pixels with any channel at 250 or above. The reduction captures the highlight problem on these fixtures. PIC2–PIC7 have no separate approved targets. The contact sheet shows their face, wall, chair and clothing colors for visual review.

| Photo | Linked pedestal at 2048×1152 | Previous near-clipped pixels | Updated near-clipped pixels |
| --- | ---: | ---: | ---: |
| PIC1 | 17 | 4.46% | <0.01% |
| PIC2 | 21 | 4.07% | 0.05% |
| PIC3 | 15 | 5.64% | <0.01% |
| PIC4 | 20 | 0.54% | <0.01% |
| PIC5 | 21 | 0.51% | <0.01% |
| PIC6 | 22 | 7.12% | 0.92% |
| PIC7 | 24 | 2.99% | <0.01% |
| PIC10 | 0 | 7.64% | 7.64% |

The image-balance captures for these eight photos are in `results/2048x1152/` and `results/960x540/`. To regenerate PIC1 and check it against the approved reference, run

```cmd
run.cmd --no-clustering --2048x1152
python tools/check_pic1_surface_balance.py results/2048x1152/PIC1_image_balance.bmp
```

Add `--series` to the checker to verify the other seven captures in the same directory, including PIC10 against its previous RGB hash. The checker accepts all three testbench sizes. On PIC1 it checks the full frame, withheld tiles and ten marked or representative regions.

The offline fitter uses the input JPEG and the approved BMP. It withholds a fifth of the 64×64 spatial tiles, weights the marked face regions, and regularizes the fit toward neighboring colors and the identity transfer in sparsely sampled cells. To reproduce the shipped ROM, install SciPy and run

```cmd
python tools/fit_reference_grade.py images/PIC1.JPG reference/PIC1_reference_balanced_2048x1152.bmp reference_balance_refit.hex
```

`tb/unit/tb_rgb_reference_grade.sv` checks the transfer over the entire RGB888 input space. `tb/unit/tb_rgb_reference_profile.sv` exercises transitions in both directions, valid gaps and overlapping frames. All ten standalone stage benches passed their raster and stream checks at 96×64 for six frames. The RGB888 sweep matched the model CRC across 16,777,216 colors. The profile bench checked 140 frames with four entries and three exits. KV260 synthesis, timing and live-camera measurements remain unverified.

## RTL source layout

| Path | Contents |
| --- | --- |
| `rtl/rgb_stream.vhd` | Top-level DUT, corrected-RGB diagnostic tap and centroid interface |
| `rtl/image_balance/` | `rgb_image_balance.sv`, the ten processing stages, shared window generator, reference grade and its ROM |
| `rtl/clustering/` | K-means engine, distance lanes, square root, LUT remapping and VHDL packages |

For Vivado, include `rtl/image_balance/gamma_cartoon.hex` and `rtl/image_balance/reference_balance.hex` as memory initialization files. The simulator launcher stages both in the working directory.

## Palettes and verification

`palettes/PIC1.hex` through `PIC12.hex` each hold 30 six-digit `RRGGBB` words. To refit them from the supplied JPEGs, run `python tools/generate_palettes.py`. The fitter applies the six-frame correction model before sampling colours. A downsampled histogram and weighted K-means estimate representative colours. Luminance bands and chroma reduction give the resulting palettes their cartoon appearance.

The VHDL testbench loads slots 1 through 30 through `centroid_lut_in` using write addresses 60 down to 31, then verifies all slots through readback. It checks frame markers and counts, compares the captured corrected RGB against the independent Python model, and calculates the expected palette colour from each corrected pixel. It follows the engine's integer-square-root distance and lowest-slot tie rule. Python writes the BMPs after the simulator reports `RTL_FRAME_PASS` and each requested capture has the expected byte count.

Questa runs the SystemVerilog stages and VHDL engine together. With `--simulator ghdl` or `--simulator nvc`, the runner also needs Verilator with timing support and its C++ build tools. It first simulates the SystemVerilog pipeline, then replays the captured RTL bytes into the VHDL classifier. A replay uses `G_PREPROCESSED_INPUT=true`. Leave this generic at its default of `false` for hardware and native mixed-language runs. The ordered hardware and testbench sources are listed in `sim/files.f`.
