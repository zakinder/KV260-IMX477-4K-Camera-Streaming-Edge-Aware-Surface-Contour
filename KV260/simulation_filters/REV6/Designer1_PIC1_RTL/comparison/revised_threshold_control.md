# Region threshold on the revised RTL

Full PIC1 simulations held the noise threshold at 4 and the contour threshold at 18. Each row used the same source photograph, RGB packing, dimensions and VHDL source. The default threshold is 6. Its capture used AXI input gaps and output backpressure. The other settings went through the shipped Questa Tcl command flow, with NVC running the VHDL. The testbench checked frame and line markers and accepted 2,359,296 pixels per run. Each decoded BMP agreed with an independent threshold-parameterized raster model at every pixel.

The reference was decoded once for scoring. The reference large-eye and small-eye median gaps are 44.79 and 37.07 luma codes. Its connected crown highlight area is 16.42%.

| T_R | RGB MAE | Exact RGB pixels | Short-fragment pixels | Isolated dark pixels | Eye gaps, large / small | Crown area | Crown F1 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 5 | 9.90656 | 1,687 | 4,190 | 1,161 | 36.59 / 23.64 | 11.828% | 0.6008 |
| 6 | 9.90222 | 1,683 | 4,129 | 1,138 | 35.93 / 24.36 | 11.837% | 0.6044 |
| 8 | 9.90623 | 1,693 | 4,260 | 1,170 | 34.89 / 24.71 | 11.621% | 0.6009 |
| 9 | 9.90782 | 1,691 | 4,161 | 1,101 | 34.69 / 22.98 | 11.614% | 0.6012 |

Among these four settings, 6 gives the lowest whole-frame RGB error, the fewest short-fragment pixels and the highest crown F1. Setting 5 gives the largest median gap in the larger eye, 8 the largest gap in the smaller eye, and 9 the fewest isolated dark pixels. Each setting leaves nine medium flat interiors in the forehead crop, compared with 20 in Designer1.

The CSV adds large- and small-eye gap and bridge errors, side-hair F1, cheek, forehead and collar patch statistics, the number of RGB pixels changed from the previous RTL, and the SHA-256 of each BMP.

## Repeat on Windows

From the extracted revised project, with Questa/ModelSim on PATH, run each command separately.

```bat
run.cmd
run.cmd region 5
run.cmd region 8
run.cmd region 9
```

A strict Designer1 mismatch returns exit code 1 after writing a successful simulation capture and comparison report. The default capture is `results/PIC1_filtered.bmp`. Threshold overrides write `results/PIC1_regionN_filtered.bmp` and their own logs and reports. Use separate shell lines so that a strict mismatch cannot skip a later simulation.

Run `score_revised_thresholds.py` with the installed NumPy, SciPy and Pillow packages to verify each capture against the model and score it.

```bat
py -3 comparison\score_revised_thresholds.py --project . --output verified_region_thresholds.csv
```

The normalized, manifest-ordered RTL SHA-256 is `3d0bdfeb2815f2fcee40a79cbb17dc7e072b54d701f2b7c48ca955c1ba5cd663`.
