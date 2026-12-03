# Region-protected smoothing for live RGB10 video

## Windows simulation

Extract this complete revision into its own folder and open Command Prompt in the folder containing `run.cmd`. Use a VHDL-2008 Questa or ModelSim installation with `vsim`, `vcom`, `vlib` and `vmap` on PATH. The host reads and compares images using Python 3.8 or later, Pillow and NumPy.

```cmd
py -3 -m pip install pillow numpy
run.cmd
```

For a first run or a console that stops printing during load, use `run.cmd smoke`. This simulates a 128 × 72 center crop of PIC1, checks all 9,216 captured RGB pixels against the integer model and writes `results/PIC1_smoke_filtered.bmp`. A successful smoke test returns 0. Then run `run.cmd` for the full frame.

Watch for `LOAD START` before elaboration, `LOAD COMPLETE` when the design has loaded, and `TB START` when simulation begins. The bench reports the first input and output handshakes, then accepted input pixels, captured output pixels and completed rows every 32,768 simulated clock cycles. Input can advance while output is still zero as the line buffers fill. If a run remains at `LOAD START`, the VHDL clock has not yet started. The last printed module name by itself does not identify a failed module. The active run prints its transcript path. For troubleshooting, retain the last transcript lines and the output of `vsim -version`.

The launcher reads `images/PIC1.JPG`, compiles the manifest in `rtl/files.f` and captures accepted output pixels into `results/PIC1_filtered.bmp`. It compares all three RGB8 channels at each coordinate with the decoded pixels of `reference/Designer1_PIC1_2048x1152.jpg`. The transcript and the comparison JSON are in `results`. To simulate another image, run `run.cmd "path\to\photo.jpg"`. A corresponding reference can be supplied as `reference/Designer1_<stem>_<width>x<height>.jpg`.

| Exit code | Meaning |
|---|---|
| 0 | The AXI simulation passed and every pixel matched the supplied reference. With a custom image that has no reference, the capture succeeded. |
| 1 | The simulation passed and the BMP was written. One or more RGB triplets differed from the reference. |
| 2 | Image preparation, HDL compilation, simulation or capture failed. |

To tune region preservation on PIC1, run `run.cmd region 8`. The Windows launcher accepts integer region thresholds from 5 through 17 while the noise and strong-contour thresholds are 4 and 18. Each override writes its own output (for example, `results/PIC1_region8_filtered.bmp`), comparison JSON and transcript.

## Region preservation

`G_REGION_TRACK_THRESHOLD` (`T_R`, default 6) controls two decisions. The first controls how strongly the tone stage blends the sector-selected color with its broader neighborhood before choosing a tone band. The second controls the existing four-band stroke-stage surface classifier. `G_NOISE_TRACK_THRESHOLD` is 4 and `G_CONTOUR_TRACK_THRESHOLD` (`T_C`) is 18.

1. `portrait_structure_vote.vhd` measures the signed luminance and opponent-color residuals of the incoming sector surface relative to the broad color. Near neighbors at spacing 3 and far neighbors at spacing 7 vote on the sign and color component of the strongest residual. Their bounded offsets estimate the center's own side of the boundary.
2. Two nested neighborhood means must lie on the same side of the broad luminance. The weaker of their signed differences limits the protection. The early score retains half-code resolution. Its response starts at `T_R` and is disabled at `2*T_C` in those units. The voted pixel carries a registered 5-bit protection strength and the 24-bit same-side color, aligned through backpressure.
3. `live_tone_pkg.vhd` tests whether blending toward the broad color would pull luminance or chroma away from the center's own side. In that case it reduces the corresponding blend weight, by up to 8 of 16 for luminance and 12 of 16 for chroma. Protection tapers from full strength at sector luminance 50 to zero at 58. The tone stage then applies the existing band arithmetic.
4. The stroke stage uses its own sustained score. Noise below 4 and fine responses below `T_R` follow the existing smoothing rules. From `T_R` through 17, supported structure can preserve the surface. At 18 and above, a sustained response becomes eligible for the existing directional ink test. Changing the upstream surface can change which individual pixels pass this test. The strong-contour threshold, ink gain, noise repair, raster addressing and display-color equations are the previous implementation.

The reference-defined eye, hair and skin crops are host-side evaluation regions. The RTL performs these operations at every coordinate using live samples. It uses no image-indexed coefficients, palette lookup or K-means.

Four full-frame RTL runs at region thresholds 5, 6, 8 and 9 used the same noise and contour settings. The default of 6 gave the lowest RGB mean absolute error and the fewest short-fragment pixels in this sweep. A threshold of 8 produced the most exactly equal triplets (1,693) and a larger smaller-eye median skin gap. Use `run.cmd region 8` to reproduce that tradeoff.

The source is a stream of RGB10 transfers. TUSER marks the first pixel and TLAST marks the last pixel in each row. The hardware operates on neighborhoods of incoming pixels. The coefficient constants and thresholds are global scalar arithmetic parameters. The host reads Designer1 only when it scores the completed simulation.

## PIC1 verification

The captured 2048 × 1152 BMP matched 1,683 of 2,359,296 decoded Designer1 RGB triplets at identical coordinates. The other 2,357,613 pixels differ. Its SHA-256 is `86fe9181f7f30dc756dec4183c4a586d4845d793d3bbe65bf90883c9080f3e52`.

| Measurement | Previous | Revised | Designer1 |
|---|---:|---:|---:|
| Equal RGB triplets | 1,687 | 1,683 | 2,359,296 |
| Mean absolute channel error (RGB8) | 9.9278 | 9.9022 | 0.0000 |
| Edge pixels in short fragments | 3,983 | 4,129 | 2,803 |
| Isolated dark pixels | 1,070 | 1,138 | 5,847 |
| Artwork chroma boundaries retained without darkening (%) | 38.76 | 38.06 | 100.00 |
| Larger eye, median skin gap above brow and eyelid | 34.32 | 35.93 | 44.79 |
| Smaller eye, median skin gap above brow and eyelid | 23.33 | 24.36 | 37.07 |
| Larger eye, column-by-column gap error | 15.29 | 15.25 | 0.00 |
| Smaller eye, column-by-column gap error | 15.40 | 15.89 | 0.00 |
| Crown highlight coverage (%) | 11.82 | 11.84 | 16.42 |
| Crown highlight overlap F1 | 0.602 | 0.604 | 1.000 |
| Side hair highlight overlap F1 | 0.657 | 0.652 | 1.000 |
| Lip opponent-color error | 3.86 | 3.72 | 0.00 |
| Cheek, largest flat region (%) | 17.20 | 17.43 | 17.29 |
| Cheek, medium flat regions | 21 | 20 | 18 |
| Cheek, medium signed-region overlap (IoU) | 0.143 | 0.143 | 1.000 |
| Forehead, largest flat region (%) | 19.18 | 19.18 | 17.03 |
| Forehead, medium flat regions | 9 | 9 | 20 |
| Forehead, medium signed-region overlap (IoU) | 0.188 | 0.186 | 1.000 |
| Jacket collar, largest flat region (%) | 4.28 | 4.27 | 3.74 |
| Jacket collar, medium flat regions | 22 | 20 | 51 |
| Jacket collar, medium signed-region overlap (IoU) | 0.256 | 0.258 | 1.000 |
| Eye and brow, matched patch purity | 0.533 | 0.588 | 1.000 |
| Upper hair, matched patch purity | 0.228 | 0.287 | 1.000 |
| Cheek, matched patch purity | 0.275 | 0.299 | 1.000 |
| Forehead, matched patch purity | 0.368 | 0.363 | 1.000 |
| Jacket collar, matched patch purity | 0.471 | 0.509 | 1.000 |
| Nose and nostrils RGB error | 13.983 | 13.979 | 0.000 |
| Background RGB error | 3.345 | 3.346 | 0.000 |

The eye gap is the luminance of the strip of skin minus the brighter of the neighboring brow and lid, measured by column. The short-fragment count counts pixels in small connected edge components. Crown and side-hair F1 compare mask overlap at corresponding coordinates. See `results/structure_summary.txt` and `results/structure_metrics.json` for masks, crop coordinates, region correspondence, change footprint and detailed comparisons. The crop sheet includes the source, two prior captures, this revision and Designer1.

## Verification runs

NVC executed the entire camera frame with continuous traffic and again with input gaps and output backpressure. Both captures were byte-identical. Every accepted 32-bit output word agreed with the independent integer raster model in the stalled run. The output was also compared with Designer1 by decoded RGB8 value at every coordinate. GHDL synthesized the complete top at the supplied dimensions. The project includes the source, simulator transcripts, directed-test summary, threshold sweep, and two previous PIC1 images. The independent threshold sweep at 5, 6, 8 and 9 is recorded in `results/revised_threshold_sweep.csv` with the repeat procedure in `comparison/revised_threshold_control.md`. FPGA utilization, placement and timing were not measured. The Questa Tcl launch flow was exercised on Linux with NVC executing VHDL. The Windows batch file targets locally installed Questa/ModelSim.

Relocated input test passed. A 512 x 384 crop starting at source (1007, 239) was decoded once from PIC1 and re-simulated with NVC as a separate, stalled AXI frame. With 80 pixels excluded along each boundary, all 78,848 interior RGB triplets reproduced their corresponding full-frame RTL outputs at a different position in the stream.

See `results/surface_and_contour_check.txt` for full-frame internal signal measurements.

## Repeat the checks

With NVC or GHDL on PATH, these commands reproduce the stressed capture, model check and five-column crop sheet. Run the second command even when the first returns 1 for an artwork difference. SciPy is needed only for the crop measurements.

```cmd
python sim/run.py --input images/PIC1.JPG --stress --trace results/accepted.u32le
python sim/check_model.py images/PIC1.JPG results/accepted.u32le
py -3 -m pip install scipy
python sim/compare_structure.py --source images/PIC1.JPG --earlier comparison/PIC1_earlier.bmp --prior comparison/PIC1_previous.bmp --new results/PIC1_filtered.bmp --reference reference/Designer1_PIC1_2048x1152.jpg --out results
```

Run `python sim/run.py --compare-only` to compare the saved BMP. With GHDL and a POSIX shell, `sh sim/synthesize.sh . build/synth` generates the full-size Verilog netlist.
