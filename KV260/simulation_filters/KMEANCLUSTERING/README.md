# KMEANCLUSTERING

See [Repository features](repository_features.md) for the architecture overview, RTL source map, palette figures, simulation modes and measured global surface results.

## Standalone global matte surface

Run `run.cmd --surface-portrait --input images/PIC4.bmp` to capture the master AXI stream directly from `surface_contour_select`. The default input is the balanced PIC1 BMP. The result is saved as `results/<stem>_SurfacePortrait.bmp`. This command now selects `axis_surface_global`, not the previous PIC99/PIC1 classifier.

The default route applies the same scene-independent operation to every pixel of each camera frame:

1. Compare the source pixel with the accepted left and upper source pixels; smooth only across low-contrast neighbours (maximum RGB difference 24, and maximum difference to the smoothed neighbour 32).
2. Classify warm, neutral, red, yellow, green, cyan, blue or magenta from the local RGB. Strong colour transitions are classified from the source pixel rather than the smoothed estimate.
3. Select the closest luma band **within that family**, from a fixed bank of 24 muted RGB888 swatches: six warm, six neutral and two per remaining hue family.
4. Suppress small patches by retaining a neighbouring palette index only when both source colours differ by at most 12 RGB codes, the family matches and the luma error is within eight codes of the optimum.

This is a hue-constrained streaming quantizer, not frame-trained k-means. The source image determines the labels; the 24 swatches are fixed. There is no first-row style selection, portrait detector, image-specific coordinate or repeated frame. One registered ready/valid output stage and two RGB history lines plus a five-bit index line (13,568 bytes of logical history at width 2048) replace the large portrait buffer. A pixel can be accepted each clock when the downstream accepts output; FPGA timing, RAM mapping and sustained 4K throughput still require Vivado validation.

### Validation

GHDL 5.0.1 ran all four original 2048 x 1152 BMPs through `tb_surface_portrait` with periodic source bubbles and output stalls. Each run passed the full pixel-count, SOF/EOL and stable-stalled-output checks. The following measurements compare the new simulated outputs to the pre-change checked-in BMPs (4-connected identical-RGB regions; tiny regions contain 1–4 pixels):

| Input | New distinct colors | Regions before | Regions after | Tiny-region area before | Tiny-region area after |
| --- | ---: | ---: | ---: | ---: | ---: |
| PIC4 | 21 | 48,932 | 6,910 | 2.483% | 0.281% |
| PIC5 | 21 | 66,781 | 15,525 | 3.432% | 0.609% |
| PIC8 | 23 | 43,744 | 11,367 | 2.239% | 0.466% |
| PIC12 | 24 | 6,482 | 2,114 | 0.325% | 0.094% |

For the saturated green/blue-dominant source pixels (channel spread ≥40), the prior output contained no corresponding saturated green/blue-dominant pixels. The new output retains that property at 99.9% of those source locations in PIC8 and 88.2% in PIC12. This metric is not exact hue fidelity. The new `tb_surface_global` feature test also checks all eight hue families and two consecutive frames with different stripe ordering.

The existing checked-in comparison images, palette CSVs and BMPs are historical legacy results; regenerate the new images with the command above.

## Legacy calibrated portrait mode

For the original PIC1/PIC99 calibrated style, run `run.cmd --surface-portrait-legacy --input images/PIC4.bmp` (output `results/<stem>_SurfacePortraitLegacy.bmp`). The legacy selector captures the first input line, chooses a grade once, then replays that line. More than one eighth olive/yellow samples selects the calibrated PIC1 grade. Other frames use the PIC99 matte grade. An unrepresentative top border can select the wrong style.

### PIC99 matte grade

The testbench feeds the original camera photograph in `images/PIC4.bmp`. The supplied illustration in `reference/PIC99.webp` is the calibration and comparison target. The RTL takes RGB pixels and AXI control signals as inputs.

1. `axis_portrait_eye_detail` finds a pair of near-neutral eye regions by local contrast, relative spacing and tilt. Per-pixel contrast distinguishes the sclera, dark iris and small iris highlights.
2. `axis_surface_portrait` computes two edge-aware color estimates. It also maintains a separable local mean of the broad color and a local mean of the absolute difference between camera luma and fine-scale luma. These measures help distinguish smooth warm skin, smooth wall shadow and textured beard of similar brightness.
3. `surface_matte_grade.vhd` contains the 24 RGB888 matte colors and the integer threshold functions. The colors were fitted offline by k-means on PIC99, with extra sampling of muted rose hues. The grade thresholds were fitted on samples from the aligned PIC4/PIC99 pair. Source luma, red–green and green–blue differences, differences across scales, surround color and texture select one palette entry. Eye codes select specific neutral entries. All output pixels use exact palette values. The registered palette index advances with the AXI data.

The original surround and texture means use four 12-bit states per column (12 KiB at width 2048) in addition to the existing spatial histories. The first-line replay buffer also stores the associated context RGB and texture. Timing and resource utilization on a KV260 have not been measured.

### Reproduce the comparison

```bat
run.cmd --surface-portrait-legacy --input images/PIC4.bmp
run.cmd --surface-portrait-legacy
run.cmd --check-features
python tools/verify_surface_eyes.py
```

On Linux use `sh sim/run.sh` with the same arguments. The verification script needs NumPy and Pillow. It checks the accepted PIC1 BMP hash, all PIC4 palette entries, two sclera/iris pairs, and rectangular image crops against the decoded reference at matching coordinates. It writes `results/PIC4_Palette_Counts.csv` and `results/PIC4_Reference_Error.csv`. The previous surface output is in `results/previous/`.

The revised thresholds use three times the calibration weight for the beard/mouth rectangle. Runtime decisions use pixel and neighborhood features throughout the frame. The new match adds a three-sample color estimate (current pixel weighted twice, plus its left and upper neighbors) and a wider horizontal/vertical illumination estimate (Q6 accumulators, gain 1/64 per axis). At width 2048 these add one RGB888 source line, one 42-bit accumulator line and 48 bits per first-line replay entry. The offline decision-tree budget increased from 610 to 740 leaves. The runtime uses the same 24 RGB888 swatches. FPGA resource utilization and timing need measurement. The 24 palette colors and paired-eye override are shared with the preceding revision.

The previous BMP in `results/previous/` is the preceding PIC99-style surface output. NVC verified PIC4 at 2048 × 1152 and reproduced the accepted PIC1 BMP byte for byte. See the region-level error CSV for the changes on the calibration pair, including the small increase in the wall-shadow crop.

![Refined PIC4 comparison and palette](results/PIC4_PIC99_Match_Palette.png)

`G_PORTRAIT=false` selects the classic five-stage surface core. In `top_rgb_processing`, Filter 4 explicitly defaults to that classic core. Set `G_SURFACE_PORTRAIT=true` in a surface-enabled build to send global matte output onward to frame clustering. Set `G_LEGACY_PORTRAIT=true` on the selector (or `G_SURFACE_LEGACY_PORTRAIT=true` on the top) together with portrait enable to restore the calibrated route.

### Paired eye detail and multiscale painterly balance

The portrait route adds `axis_portrait_eye_detail` ahead of `axis_surface_portrait`. It computes tile-average luminance and chroma from accepted input pixels, tests near-neutral highlights against lid, iris and skin neighbors at two scales, and searches for two coherent responses with compatible spacing and tilt. The two sclera/iris windows follow detected evidence in the frame. The output combines source-pixel contrast and chroma with those windows to choose the sclera, iris or highlight entry in the PIC99 grade. The original calibrated PIC1 grade uses its own 24-entry portrait palette.

At 2048 pixels wide the detector uses 8×8 tiles and a 168-line rolling RGB buffer (1,032,192 bytes), plus descriptors and smoothing histories. Detection and band output backpressure the input. The pipeline is intended for a ready/valid source; continuous-camera throughput, memory inference and FPGA timing have not been validated. The detector targets a single near-frontal portrait; closed eyes, strong tilt, small faces and glasses can reduce or misdirect the response.

Run the legacy surface command on both bundled inputs, then `python tools/verify_surface_eyes.py` to check PIC1 and the four PIC4 eye-region probes. The probe coordinates are used only by the verification tool.

## Direct RTL paths

Shared VHDL packages live in `rtl/shared/`: `rgb_live_matte_pkg.vhd`, `portrait_grade.vhd`, and `feedback_profiles.vhd`.

| Top entity | Processor and source |
| --- | --- |
| `top_rgb_processing` | `rgb_frame_kmeans` directly receives external RGB for Filters 1–3 or the selected surface stream for Filter 4. |
| `top_live_cluster` | `rgb_live_cluster` receives RGB and its aligned family ID. The live image testbench supplies `family(pixel)`. |
| `top_palette_feedback` | `feedback_quantizer` receives the gated stream and palette transactions from the frame-update controller. |
| `rgb_kmeans_cluster_engine` | Standalone legacy stored-profile processor with its original LUT addressing and streaming behavior. |

The previous engine mode generics have been removed. Integrations that selected frame, live, or feedback at the old engine should instantiate the corresponding top or processor. PIC4 verification outputs are in `results/` and `results/feedback/`. See `results/PIC4_verification/PIC4_equivalence.csv` for baseline and refactored hashes.

## Adaptive palette feedback for video

The streaming entry point is `rtl/top_palette_feedback.vhd`. It instantiates `feedback_quantizer` directly, reads the active palette and per-band measurements through `centroid_lut_out`, then writes a complete shadow palette back through `centroid_lut_in`. The matcher activates the shadow palette on the next accepted SOF. Source and sink must honor ready/valid. The externally supplied channel record carries x/y and SOF/EOL/EOF for a complete W × H raster. This path streams directly and needs only one history line for the optional portrait preprocessing.

| Windows command | Simulation |
|---|---|
| `run.cmd --live --input images/PIC4.bmp` | Direct live processor with the eight-family classifier and reset palette |
| `run.cmd --feedback-portrait` | Filter 1 preprocessing and the verified 24-color portrait palette with temporal feedback |
| `run.cmd --feedback-rank` | Five unique ordered bands from the existing 30-slot Extra Flat profile, expanded into RGB using each pixel's channel ordering |
| `run.cmd --feedback-resize` | Portrait mode with a changing budget: 24 bands on frame 1, 23 on frame 2, 24 on frame 3 |
| `run.cmd --check-features` | Regression tests including a single-band scene cut and deadband test |

Use the same flags with `sh sim/run.sh` on Linux. The feedback image tests accept `--input path.bmp`. The testbench streams three frames through one DUT without resetting it. Frame 1 uses the input as supplied. Frames 2 and 3 both add 36 to red and 12 to green, saturating at 255 before preprocessing. The matching inputs on frames 2 and 3 isolate the effect of feedback. Each file in `results/feedback/` is a testbench-generated BMP, a comparison image, or verification data.

### Palette semantics and controls

* Set the PROFILE generic to a table of type `rgb_k_range(0 to 30)`, and set K to the number of populated physical slots, starting at 1. Slot 0 is excluded. With ORDERED=false the record's three fields carry R, G and B. With ORDERED=true they carry descending max/mid/min. Equal input channels use stable R/G/B priority. Duplicate profile entries share the lowest numbered logical band. Padding beyond K is ignored; black inside K is valid. An arbitrary legacy bank with a special remap needs the corresponding encoding adapter.
* The initial PORTRAIT_LUT is the ordered slot readback of the verified Filter 1 simulation. CARTOON=true applies its smoothing and portrait grade upstream of assignment. In the fixed portrait preset the original anchors stay constant. A frame is never partially recolored.
* Per band, sum pre-quantization bytes and count assigned pixels. If count is at least max(1, floor(W×H/65536)), compute the rounded channel mean. Average it with the anchor, then move the old channel one eighth of the difference using signed nearest rounding. Limit movement to ±12 RGB codes about the anchor, clipped to 0–255. Smaller counts hold their old band. If over half the pixels exceed squared RGB residual 2304, reset the next palette and budget layout to their profile defaults.
* With RESIZE=true, requested_bands is sampled at accepted SOF. Zero requests the native number of distinct profile entries. The controller merges or splits at most one pair per frame, up to the native distinct count. A merge minimizes the occupancy-weighted increase in squared error with eight fractional bits. A split selects the highest-error band with two distinct observed colors, using its first sample and the sample farthest from it. Resized slots receive new anchors. Disabled slots mirror slot 1. Fixed portrait mode leaves the budget constant.
* During the inter-frame update the controller backpressures input. In fixed mode it issues one registered active read, one mean read, calculation and one write per physical slot. Resizing adds statistics reads and a serial scan of candidate pairs. Variable divisions and the parallel nearest-color path require timing and resource evaluation on the target FPGA.
* On the adaptive engine interface, read addresses 1…K return active colors. Address 32+j returns the observed mean, with bit 24 indicating adequate occupancy and bit 25 indicating a frame cut. Additional resize windows at offsets 64, 96, 128, 160 and 192 return population, low/high residual-energy words and the two split samples. Writes at 1…K stage the next palette, with 0 idle. `write_slot` and `write_color` expose the exact transactions driven by the controller. The original engine modes keep their own address maps.

### Verification artifacts

The package includes nine full-size feedback BMPs, the frame-by-frame bus writes in `lut_writes.csv`, and the measured results in `verification.csv`. Run `python tools/verify_feedback.py` from the project root to compare the included images and traces with a software reference (Python, NumPy, Pillow and a C++17 compiler named g++). The reference uses the same fixed portrait transfer coefficients and independently computes spatial smoothing, pixel assignment, occupancy, color updates and budget changes.


## Original frame-learning presets

The image testbench reads a 24-bit BMP, drives RGB10 through `top_rgb_processing`, and saves the accepted output pixels to `results/`. The default input is `images/PIC1_reference_balanced_2048x1152.bmp`. Each preset captures and learns its own palette from the current frame.

| Questa command | Input to the learner | Default colors | Output for PIC1 |
| --- | --- | ---: | --- |
| `run.cmd --Filter1` | Edge-aware horizontal and vertical smoothing with the portrait color grade | 24 | `results/PIC1_Filter1.bmp` |
| `run.cmd --Filter2` | External RGB, natural color | 24 | `results/PIC1_Filter2.bmp` |
| `run.cmd --Filter3` | External RGB, broad poster bands | 9 | `results/PIC1_Filter3.bmp` |
| `run.cmd --Filter4` | External RGB through the Filter_Num_1 muted-matte surface contour core | 16 | `results/PIC1_Filter4.bmp` |

Filter 1 also writes `results/PIC1_filtered.bmp`. Filters 2 and 3 use the same RGB distance metric. Their palette sizes control how much tonal detail survives. Filter 1's pre-grade was calibrated on the project portrait. Filters 2–4 learn in the color space of the selected source.

![Four PIC1 results from the VHDL testbench](results/PIC1_cartoon_comparison.jpg)

## Run the simulation

Run these commands from this directory with Questa on PATH. The Windows runner sets up its work library and compiles the VHDL-2008 sources in dependency order.

```bat
run.cmd --FilterAll
run.cmd --Filter3 --input "images\my_frame.bmp" --colors 12 --passes 3
run.cmd --check-features
```

On Linux, the equivalent entry point is `sh sim/run.sh`. It needs Tcl and NVC on PATH, or an `NVC` environment variable pointing to its executable. The runners read the dimensions from the BMP. Input must be an uncompressed 24-bit Windows BMP with a 40-byte DIB header and pixel data starting at byte 54. Both row orientations and padded rows are supported. All presets default to five Lloyd updates. The image bench checks the complete raster, SOF/EOL/EOF, stable output during backpressure, and membership of each output pixel in the palette read from the DUT.

## RTL and palette control

- `rtl/Clustering/rgb_kmeans_cluster_engine.vhd` implements the legacy stored-profile path. The frame, live and feedback processors each have a separate directory under `rtl/`. Their direct parents are `top_rgb_processing`, `top_live_cluster` and `top_palette_feedback`, respectively.
- `rtl/muted_matte_painterly_smoothing_filter/` contains the seven VHDL files copied from Filter_Num_1. `rtl/top_rgb_processing.vhd` connects the surface stream to the learner. In a build with `G_INCLUDE_SURFACE=true`, set `use_surface` for filtered input and clear it for external RGB. Present the choice with the frame's SOF and hold it while SOF is stalled.
- `COLORS` selects 1–30 active centroid comparisons. The learner initializes from up to 1,024 stratified samples, weighting each new seed by its squared distance to the nearest selected center. Each subsequent Lloyd pass assigns **every pixel** to a center and computes the rounded RGB mean of each cluster. An empty cluster retains its previous center. A balanced comparator tree uses exact squared Euclidean distance, which preserves Euclidean ordering and resolves ties in favor of the lower slot.
- The final palette stays fixed through quantization. Its RGB values and the saved BMP are 8 bits per channel. The streaming interface expands the channels to RGB10 by appending two zero bits. The testbench removes those bits when writing the BMP.

| Learned-mode host interface | Behavior |
| --- | --- |
| `k_ind_r=1..COLORS` | Registered read of the last published palette as `0x00RRGGBB`. The completed palette remains readable while the next one trains. |
| `k_ind_w=1..COLORS` | Stage one RGB888 seed from `centroid_lut_in` on the rising edge. Write all slots before the desired frame. Index 0 is idle. |
| `centroid_lut_select=0` | Initialize the frame's centers from its image samples. |
| `centroid_lut_select=1` | Initialize from the staged seed bank if complete, then train on the current frame. Before the first complete set, the learner falls back to image-derived seeds. During a partial rewrite, it uses the preceding complete set. |
| `k_ind_r=250` | Bit 0 indicates a published palette, bit 1 indicates that the published frame used host seeds, and bit 2 indicates that a complete seed bank is available. |

For feedback, read the published slots, write their low 24 bits back through the seed port, then select the staged bank for the next SOF. A new set becomes available only after all slots have been written. The external SOF captures the requested seed configuration, including when the surface core delays the first pixel.

## Frame timing and memory

The source transfers a pixel when `valid` and `frame_input_ready` are high on a rising edge. The learned path captures one frame, rereads it for each training pass, then emits its nearest-center pixels. The sink accepts a valid output when `frame_output_ready` is high. The learner holds its output while the sink stalls. A source that cannot honor backpressure needs buffering.

At 2048 × 1152 the RGB888 frame store alone requires 7,077,888 bytes (6.75 MiB). This project models the storage in RTL. A KV260 live-camera implementation at this size needs an appropriate frame-memory implementation, such as DDR with a DMA interface. Board timing, bandwidth and camera frame rate require hardware verification.

## Verified simulation outputs

On the included 2048 × 1152 PIC1, NVC 1.23.1 ran all four presets at five training passes. Filter 1 reproduced the earlier 24-color portrait BMP byte-for-byte. Filters 2 and 3 matched an independent integer Lloyd reference on all 2,359,296 pixels. For Filter 4, a separate Filter_Num_1 run processed the original input, and independent 16-color clustering of that output matched every pixel of the integrated result.

Additional 320 × 180 tests covered two IMX477 camera scenes: PIC4 with 24-color natural and 16-color muted matte, and PIC7 with 9-color poster. All three comparisons had zero RGB pixel differences. Directed tests passed under both NVC and GHDL. They cover exact means, iteration count, Euclidean ranking, ties, empty clusters, palette feedback, legacy LUT access, source switching, and stalls. The Windows Questa script is supplied for local execution.

## Filter 1 portrait revision

The frame learner retains the calibrated grade for frames with substantial olive/yellow chroma. Other frames use an edge-smoothed, luminance-preserving matte transform before training. The selection is made once per captured frame. Cartoon mode stores an extra lightness byte per pixel and takes two additional clocks per pixel before training. The previous direct-refactor equivalence CSV is historical for PIC4 Filter 1.

In the alternate portrait grade, relative red excess controls blending into six reference skin tones. Smoothed luminance selects the tone and softens the transitions. Bright, weakly colored surfaces use a low-chroma matte transfer. The default PIC1 Filter 1 output is byte-identical to the accepted BMP.
