# Surface-trained RGB clustering

Run `run.cmd` from Windows CMD with Questa on PATH for PIC1, or `run_img1_img12.cmd` for the twelve supplied images. For a single image use `run.cmd images\PIC4.JPG`. The same adaptive pipeline is available with `python sim/run_ghdl.py images/PIC4.JPG`. Each run writes `results/PICn_filtered.bmp`.

## Pixel and palette paths

The RGB10 wrapper `surface_contour_select` feeds the RGB888 `pic2_filter_axis`. Three edge-aware surface passes use tap spacings 1, 3 and 6. Pass three registers its `blend_mean` alongside its output RGB under the same pipeline enable. The mean trains the palette. The blended output pixel selects its nearest palette entry in mode 16 of `rgb_kmeans_cluster_engine`. The filter retains the aligned surface RGB and moves each 8-bit channel toward the selected centroid by one eighth of its distance (rounded, capped at three levels). This preserves gradients that previously collapsed to a single palette color. The guided RGB then passes through `axis_tone_contour` and `axis_contour_finish`. The default finishing stage uses unity chroma gain and interpolated luma to preserve skin tones and gentle gradients.

* On the first filtered frame after reset, surface RGB passes directly to the finishing stages while the palette is learned. Subsequent frames use the previous filtered frame's palette. The still-image testbench streams its JPEG twice and writes the second output.
* `surface_palette` counts accepted means in 64 bins using the two high bits of each channel, retaining full RGB sums. It selects the most populous bin in each occupied RGB octant before taking additional bins by population. Each centroid is the per-channel integer mean. Unused slots repeat the first selected color. Bin-index order breaks frequency ties.
* The controller pauses the next frame at the third-pass interface while selecting and loading entries. The first 64-bin scan gives the old frame time to leave the free-running cluster pipeline. Bank-2 write addresses 60 down to 31 load lanes 1 through 30. The controller holds the last write for the shadow-to-active copy, then checks every registered active-bank readback against the generated color in simulation. A FIFO reserves capacity for in-flight pixels when downstream stalls. Upstream must honor AXI ready.
* The wrapper retains the palette across normal frame drains. Reset restarts training. The palette follows the last filtered scene, so a scene cut can use the preceding scene's colors for one frame.

## Verification and legacy comparison

`tb_surface_image` checks output frame geometry and defined RGB on both frames. Add `--gaps` to the GHDL command to exercise source bubbles and downstream stalls. The standalone `tb_surface_cluster` checks exact per-pixel colors across three different palette conditions and verifies stable output under backpressure. After compiling `sim/sources.txt`, run `vsim -c work.tb_surface_cluster -do "run -all; quit"` or `ghdl -r --std=08 tb_surface_cluster --assert-level=error` in the compiled work directory.

For the original single-frame engine-only flow, pass a LUT explicitly with `run.cmd images\PIC4.JPG config\centroids.txt` or `python sim/run_ghdl.py images/PIC4.JPG --lut config/centroids.txt`. Each LUT line contains a decimal mode, decimal write index and six-digit hexadecimal word. The GHDL runner accepts `--output` for side-by-side comparisons. Existing checked-in BMPs predate the adaptive flow.
