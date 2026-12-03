# v15 region-threshold control

This control isolates the effect of changing `G_REGION_TRACK_THRESHOLD` in the original v15 four-band project. It uses the complete 2048 × 1152 source frame. The noise threshold stays at 4, the contour threshold at 18. The original archived project has SHA-256 `ea0dd081e19bacff61d7dd4d70904b21b11ab28cc9bb9cdc09c605948b81ebdf`. The script also checks the extracted RTL manifest and the source BMP.

`threshold_sweep.csv` contains all 13 legal integer settings. The captures were calculated with the archived integer raster model and measured against the decoded Designer1 JPEG. The original setting of 6 reproduces the shipped v15 simulation BMP byte for byte, SHA-256 `8bd7f8b150fee29e2047819c0f7507a06d779aa9535e9eb6d65e9741269e56b5`. A separate full-frame NVC run at 16 produced the predicted BMP SHA-256 `394b879adf0e1f651ff253df4d0d188785cfb0170df6109e1558441787f9360e`. The final project is measured separately.

| Original v15 metric | T_R = 5 | T_R = 6 | T_R = 9 | T_R = 16 | T_R = 17 |
|---|---:|---:|---:|---:|---:|
| Mean absolute RGB-channel error | 9.93055 | 9.92780 | 9.92520 | 9.92312 | 9.92328 |
| Exact RGB pixels | 1,681 | 1,687 | 1,689 | 1,704 | 1,700 |
| Pixels on short contour fragments | 4,133 | 3,983 | 3,983 | 4,136 | 4,130 |
| Isolated dark pixels | 1,135 | 1,070 | 1,043 | 1,057 | 1,067 |
| Large eye gap error | 15.299 | 15.286 | 15.251 | 15.214 | 15.217 |
| Small eye gap error | 15.487 | 15.398 | 15.709 | 16.005 | 16.083 |
| Crown highlight area (%) | 11.875 | 11.819 | 11.609 | 11.499 | 11.501 |

Among the 13 settings, 6 gives the smallest small-eye gap and bridge errors. Settings 6 and 9 tie for the fewest short-fragment pixels. Setting 5 captures the most crown highlight area and gives the best crown mask F1 (0.60279). It also gives the highest whole-frame RGB error and isolated dark-pixel count. Setting 16 gives the lowest whole-frame RGB error. Setting 17 ranks second for whole-frame RGB error and last for small-eye gap error.

| Five inspection regions | Observed range across the 13 settings | Designer1 |
|---|---|---|
| Eye | Small-eye median gap 21.78–23.33 luma codes | 37.07 |
| Hair | Crown highlight area 11.49–11.88% | 16.42% |
| Cheek | Largest flat patch 17.179–17.218% | 17.290% |
| Forehead | Largest flat patch 19.176–19.190% | 17.035% |
| Jacket collar | Largest flat patch 4.228–4.277% | 3.741% |

## Repeat the control in RTL

Place `repeat_v15_sweep.py` and `threshold_sweep.csv` together. From that folder, point the command to the original extracted v15 directory containing `rtl`, `images` and `sim`. The runner copies v15 sources to a temporary directory, changes the one top-level generic, runs the full VHDL testbench for every selected setting, and verifies each rendered BMP against the corresponding CSV checksum.

```bat
py -3 repeat_v15_sweep.py --project "C:\pic1\v15\Designer1_PIC1_RTL" --simulator questa --thresholds 5 6 16
```

Omit `--thresholds` to run all 13 settings. Use `--keep captured-controls` to retain the verified BMPs. The runner also accepts `--simulator nvc` and `--simulator ghdl`. Python needs NumPy and Pillow.
