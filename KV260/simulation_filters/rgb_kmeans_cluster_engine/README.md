# RGB K-means cluster engine

The hardware top is `rgb_balanced_kmeans`. It conditions the incoming RGB stream before `rgb_kmeans_cluster_engine` compares a pixel with its 30 programmed centroids. For still-image simulation, the runner loads one palette per photograph and writes the clustered output to a BMP.

![PIC1 through PIC12, clustered from corrected RGB, with their programmed palettes](reference/PIC1_to_PIC12_cartoon_palettes.jpg)

## Run on Windows

Install Python, NumPy and Pillow (`py -3 -m pip install numpy "Pillow>=9.1"`). For a native mixed-language run, use Questa or a mixed-language ModelSim installation with `vsim`, `vlib`, `vlog` and `vcom` on PATH. From this folder:

| Run | Command | Output |
| --- | --- | --- |
| PIC1, full size | `run.cmd` | `results/PIC1_filtered.bmp` |
| One other image | `run.cmd images\PIC4.JPG` | `results/PIC4_filtered.bmp` |
| All twelve, full size | `run_img1_img12.cmd` | `results/PIC1_filtered.bmp` through `PIC12_filtered.bmp` |
| All twelve, quick preview | `run_img1_img12.cmd --max-width 256` | `results/preview_256/` |

Full-size output is 2048 × 1152 for the included photos. The testbench repeats each photo six times so that the automatic stages can measure successive frames and apply their gains. It captures frame six. This is a still-image test procedure. Live hardware accepts successive camera frames. Logs are in the output directory's `logs/` folder.

## Pixel path

| Order | Stage | Default in the wrapper |
| --- | --- | --- |
| 1 | Black-level removal | Estimate a low percentile, subtract a common RGB pedestal, and rescale the available range. |
| 2 | Bad-pixel correction and noise reduction | A 3×3 window clamps isolated outliers and smooths similar neighbours. Image borders are replicated. |
| 3 | Automatic white balance | Estimate red and blue gain from near-gray pixels, with a gray-world fallback. Green is the reference. |
| 4 | Colour-correction matrix | Identity coefficients preserve the white-balanced RGB values. No measured IMX477 matrix is supplied. |
| 5 | Automatic digital exposure | Target a centre-weighted mean luma of 110 and limit gain using a highlight target of 235. |
| 6 | K-means classification | Select the nearest programmed centroid in corrected RGB space. |

Set `G_WIDTH` and `G_HEIGHT` to the active raster. The VHDL wrapper takes RGB888 from bits 9:2 of each incoming 10-bit channel. It presents corrected RGB in the same bit positions to the engine and on the diagnostic output `corrected_rgb`. Valid can pause between pixels. SOF accompanies the first valid pixel and EOL the last valid pixel of each line. The spatial stage drains the bottom border, and the wrapper propagates the emitted pixel's markers and reconstructs raster coordinates. Digital gains latch on a frame boundary.

## Palettes and verification

`palettes/PIC1.hex` through `PIC12.hex` each hold 30 six-digit `RRGGBB` words. To refit them from the supplied JPEGs, run `python tools/generate_palettes.py`. The fitter applies the six-frame correction model before sampling colours. A downsampled histogram and weighted K-means estimate representative colours. Luminance bands and chroma reduction give the resulting palettes their cartoon appearance.

The VHDL testbench loads slots 1 through 30 through `centroid_lut_in` using write addresses 60 down to 31, then verifies all slots through readback. It checks frame markers and counts, compares the captured corrected RGB against the independent Python model, and calculates the expected palette colour from each corrected pixel. It follows the engine's integer-square-root distance and lowest-slot tie rule. Python publishes the BMP only after the simulator reports `RTL_FRAME_PASS` and the captured size is correct.

Questa runs the SystemVerilog stages and VHDL engine together. With `--simulator ghdl` or `--simulator nvc`, the runner also needs Verilator with timing support and its C++ build tools. It first simulates the SystemVerilog pipeline, then replays the captured RTL bytes into the VHDL classifier. A replay uses `G_PREPROCESSED_INPUT=true`. Leave this generic at its default of `false` for hardware and native mixed-language runs. The ordered hardware and testbench sources are listed in `sim/files.f`.
