# RGB K-means cluster engine

The hardware and testbench DUT is `rgb_stream`. It instantiates `rgb_image_balance` followed by `rgb_kmeans_cluster_engine`. All ten image-balance stages process the incoming RGB stream before the engine compares each corrected pixel with its 30 programmed centroids. For still-image simulation, the runner loads one palette per photograph and writes the final image-balance and clustering outputs to separate 24-bit BMPs.

The existing contact sheet in `reference/` shows the earlier five-stage pipeline. Run the preview command below to view the current ten-stage results.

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

| Order | Stage | Default in the wrapper |
| --- | --- | --- |
| 1 | Black-level removal | Estimate a low percentile, subtract a common RGB pedestal, and rescale the available range. |
| 2 | Bad-pixel correction and noise reduction | A 3×3 window clamps isolated outliers and smooths similar neighbours. Image borders are replicated. |
| 3 | Automatic white balance | Estimate red and blue gain from near-gray pixels, with a gray-world fallback. Green is the reference. |
| 4 | Colour-correction matrix | Identity coefficients preserve the white-balanced RGB values. No measured IMX477 matrix is supplied. |
| 5 | Automatic digital exposure | Target a centre-weighted mean luma of 110 and limit gain using a highlight target of 235. |
| 6 | Histogram contrast | Use frame statistics to stretch contrast at half strength. |
| 7 | Gamma / tone curve | Apply the supplied cartoon lookup table equally to R, G and B. |
| 8 | Local contrast | Use a 16 × 8 grid of tile means to adjust local detail and brightness. |
| 9 | Saturation balance | Adjust saturation automatically, with protection for dark and skin-tone regions. |
| 10 | Edge-preserving smoothing | Run three 3×3 bilateral passes immediately before centroid comparison. |

Set `G_WIDTH` and `G_HEIGHT` to the active raster. The VHDL wrapper takes RGB888 from bits 9:2 of each incoming 10-bit channel. It presents corrected RGB in the same bit positions to the engine and on the diagnostic output `corrected_rgb`. Valid can pause between pixels. SOF accompanies the first valid pixel and EOL the last valid pixel of each line. Each stage forwards valid, SOF and EOL alongside its output pixel. The spatial filters replicate the image borders and drain the last row. EOF and raster coordinates are derived from the emitted stream after the last bilateral pass. Digital gains latch on a frame boundary.

## RTL source layout

| Path | Contents |
| --- | --- |
| `rtl/rgb_stream.vhd` | Top-level DUT, corrected-RGB diagnostic tap and centroid interface |
| `rtl/image_balance/` | `rgb_image_balance.sv`, the ten processing modules, the shared window generator and gamma tables |
| `rtl/clustering/` | K-means engine, distance lanes, square root, LUT remapping and VHDL packages |

For Vivado, add `rtl/image_balance/gamma_cartoon.hex` as a memory initialization file so the gamma ROM can load it. The Python simulator launcher stages this file automatically.

## Palettes and verification

`palettes/PIC1.hex` through `PIC12.hex` each hold 30 six-digit `RRGGBB` words. To refit them from the supplied JPEGs, run `python tools/generate_palettes.py`. The fitter applies the six-frame correction model before sampling colours. A downsampled histogram and weighted K-means estimate representative colours. Luminance bands and chroma reduction give the resulting palettes their cartoon appearance.

The VHDL testbench loads slots 1 through 30 through `centroid_lut_in` using write addresses 60 down to 31, then verifies all slots through readback. It checks frame markers and counts, compares the captured corrected RGB against the independent Python model, and calculates the expected palette colour from each corrected pixel. It follows the engine's integer-square-root distance and lowest-slot tie rule. Python writes the BMPs after the simulator reports `RTL_FRAME_PASS` and each requested capture has the expected byte count.

Questa runs the SystemVerilog stages and VHDL engine together. With `--simulator ghdl` or `--simulator nvc`, the runner also needs Verilator with timing support and its C++ build tools. It first simulates the SystemVerilog pipeline, then replays the captured RTL bytes into the VHDL classifier. A replay uses `G_PREPROCESSED_INPUT=true`. Leave this generic at its default of `false` for hardware and native mixed-language runs. The ordered hardware and testbench sources are listed in `sim/files.f`.
