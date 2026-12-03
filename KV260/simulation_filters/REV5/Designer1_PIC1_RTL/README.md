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
4. The stroke stage uses its own sustained score. Noise below 4 and fine responses below `T_R` follow the existing smoothing rules. From `T_R` through 17, supported structure can preserve the surface. At 18 and above, a sustained response becomes eligible for the existing directional ink test. Changing the upstream surface can change which individual pixels pass this test. The contour threshold is 18. The revised surface and tone stages can change the resulting ink decisions.

The reference-defined eye, hair and skin crops are host-side evaluation regions. The RTL performs these operations at every coordinate using live samples. It uses no image-indexed coefficients, palette lookup or K-means.

## Hairline and shade transitions

The smoother sharpens supported structure and rejects strong neighboring taps on the opposite side of a signed boundary. The tone path limits banding on smooth gradients, tapers the warm shadow response and requires broader luminance support before lifting a local dark-region highlight. Bright, low-chroma neighborhoods recover some of the incoming opponent color. All decisions use live pixel neighborhoods.

## Full-frame verification

NVC simulated PIC1 through PIC6 at 2048 × 1152. PIC1 used input gaps and output backpressure. All six BMPs matched their integer model captures byte-for-byte. GHDL synthesized the full-size VHDL top. FPGA implementation timing and the Windows launcher were not tested in this run.

| PIC1 measurement | Previous REV5 | Revised | Designer1 |
|---|---:|---:|---:|
| Full-frame RGB mean absolute error (8-bit codes) | 9.9022 | 9.8028 | 0 |
| Exactly matching RGB triplets | 1,683 | 1,725 | 2,359,296 |
| Crown highlight minus nearby dark hair (two 5 × 5 means) | 80.6 | 41.6 | 36.6 |

See [the five marked crops](results/hairline_review.png), [regional and bright-neutral measurements](results/tone_revision.csv) and [the pixel comparison](results/PIC1_filtered_comparison.json). The structure reports, threshold sweep and sequence verification from the previous REV5 revision are historical.

## Repeat the simulation

Run `run.cmd` for PIC1 or `run_img1_img6.cmd` for PIC1 through PIC6. Batch continues after an artwork difference and returns 1 when any finished capture differs from its reference. Each output is stored under `results/PICn_filtered.bmp`.

With NVC or GHDL on PATH, capture the accepted AXI words and check them against the raster model:

```cmd
python sim/run.py --input images/PIC1.JPG --stress --trace results/accepted.u32le
python sim/check_model.py images/PIC1.JPG results/accepted.u32le
```

Run the second command even when the first reports a reference mismatch. To reproduce the CSV, supply a folder containing the six previous BMPs:

```cmd
python sim/measure_tone_revision.py path/to/previous/results results results/tone_revision.csv
```
