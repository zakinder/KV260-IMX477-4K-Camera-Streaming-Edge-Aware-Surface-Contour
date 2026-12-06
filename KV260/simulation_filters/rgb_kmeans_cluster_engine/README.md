# RGB K-means cluster engine

The hardware and testbench DUT is `rgb_stream`. It instantiates `rgb_image_balance` followed by `rgb_kmeans_cluster_engine`. The balance wrapper uses ten processing stages. Frames with a raised black pedestal can use a calibrated RGB transfer and a regional correction in parallel with stages 7–9 before the final bilateral smoothing. The engine compares each corrected pixel with its 30 programmed centroids. The runner can exercise the live palette generator or load an external palette. It writes the final image-balance and clustering taps to separate 24-bit BMPs.

The checked-in image examples are from the preceding color profile. Run the balance-only command below to regenerate the refined outputs from this revision.

## Closed-loop live matte

Run PIC4 with camera gain and the feedback palette from this directory.

```cmd
run.cmd PIC4 --2048x1152 --feedback-matte
```

The runner writes the two BMPs to `results/2048x1152/feedback_matte/`. On the KV260
top `rgb_stream`, select `G_FEEDBACK_MATTE=true`, `G_PREPROCESSED_INPUT=false`
and `G_PRESERVE_CAMERA_GAIN=1`. The existing ten-stage balance produces the input
to the shared portrait grade, whose color mapping was fitted offline against the
references. The hardware applies that mapping to the live stream.

In feedback mode, both detail tests examine the balanced camera stream. The eye
test looks for a low-chroma patch near a dark rim and requires two neighboring
luminances within six codes. The strand test compares a sample with ridges and
both flanks on the preceding row. Repeated texture and the existing fine, medium
and broad portrait measurements guide a bounded brightness adjustment. The
original graded RGB and family reach the selection stage together. A confirmed
eye patch takes priority, followed by a supported strand. Other samples retain
their graded RGB and family. The six skin slots and feedback update are shared
by every frame. The coefficients were selected offline using PIC1, PIC4 and PIC5.

1. `rgb_feedback_surface` takes the graded pixel and its color family. Within a
   row and family, it blends three parts of the previous filtered pixel with one
   part of the current pixel when every RGB channel is within 64 codes. Stronger
   edges and the first pixel in a row restart the filter.
2. `rgb_live_cluster` finds the nearest centroid in the eligible family and returns
   clustered RGB and its winning slot on the same cycle. The thirty slots reserve
   six for skin, twelve for neutrals and two for each of six accent families.
3. `rgb_feedback_palette` samples every sixteenth valid clustered pixel. It aligns
   the corresponding filter input with the winner through the four-clock classifier.
   That slot accumulates `(3 * filtered_RGB + clustered_RGB + 2) / 4` per channel
   using integer division. The clustered RGB damps movement toward the new samples.
4. At output EOF the learner snapshots its statistics, then reads entries 60 down
   to 31 through `k_ind_r` and `centroid_lut_out`. Host reads have priority. A new
   input SOF during that scan restarts the scan to keep readback coherent. Slots
   with fewer than four samples retain their active color. Other slots move to the
   sample mean, limited to 12 codes per channel per update.
5. The learner writes thirty RGB888 words through `k_ind_w` and `centroid_lut_in`.
   The engine activates a complete bank at the next accepted SOF. With short frame
   blanking a bank can take an extra frame to appear. If readback or division is
   still busy at EOF, the learner skips that frame's statistics and continues video.
   The reset bank gives immediate first-frame output.

For fast experiments from a saved balance BMP, the same independent integer model
can preview six repeats of that balanced frame and score the result against a
same-size JPEG. The reference is used only for scoring. The preview starts from
seeds and repeats the supplied balance tap, so it can differ from a camera whose
balance changes during startup.

```cmd
python -m tools.check_feedback_matte PIC4_image_balance.bmp PIC4_feedback_preview.png --reference PIC4_filtered.jpg
```

The drained-frame testbench reads back every active bank. The Python scoreboard
recomputes those banks from the actual balance tap and compares every final RGB
pixel. The packed-frame unit in `tb/unit/tb_feedback_palette.vhd` checks EOF
sampling, valid gaps, a busy host read port and frame-boundary activation.

## Live adaptive six-tone matte

Run either capture from this folder. Both commands select the same IMX477 camera-gain setting.

```cmd
run.cmd PIC4 --960x540 --live-matte
run.cmd PIC5 --960x540 --live-matte
```

Outputs go to `results/960x540/live_matte/`. For hardware, instantiate `rgb_stream` with
`G_LIVE_MATTE=true`, `G_PREPROCESSED_INPUT=false`, the camera dimensions and
`G_PRESERVE_CAMERA_GAIN=1`. The existing channel interface consumes one pixel per valid clock.
The live path uses one compiled portrait model for every input frame.

* `rgb_live_portrait_grade` applies a rounded 5×5 RGB mean, then updates
  medium and broad RGB estimates every eighth column in Q8.6 arithmetic.
  The medium estimate uses horizontal and vertical update weights of 1/4 and
  1/16. The broad estimate uses 1/32 and 1/256. A shared twelve-level
  decision tree uses these estimates, local RGB, luma and chroma to grade
  each pixel. A 5-of-9 vote suppresses small breaks within compatible
  colors. The windows follow accepted samples and replicate borders for the
  mean. They require no look-ahead or stored frame.
* `rgb_live_palette` trains all thirty centroids directly from the stream of
  voted portrait colors, before highlight and strand refinement. One in
  sixteen valid samples contributes to its color family's accumulator.
  Palette construction and lookup therefore operate in the same color grade.
  The first frame uses seed centroids until a learned bank is ready.
* The fitting tool uses balanced input BMPs and decoded reference JPEGs.
  To regenerate the compiled table with scikit-learn installed, run
  `python tools/fit_live_portrait.py <balanced-BMP-directory> <extracted-reference-directory> PIC1 PIC2 PIC3 PIC4 PIC5 PIC6 PIC7`.
  Leaves use the reference median on uniform surfaces and blend toward the mean
  as the interquartile luminance range grows from 8 to 32 RGB codes.
  One fifth of the 64×64 spatial blocks in each image is held out from
  fitting. Simulation and hardware do not read the reference images or use
  picture identifiers.
* `rgb_live_highlights` uses four rows of balanced luminance and short horizontal taps
  to refine the pixel sent to the classifier. A supported, low-chroma highlight next
  to a dark rim can recover a scleral crescent. A local peak or valley across a row
  can recover a narrow light strand in dark texture. Both responses select colours
  from the existing neutral ramp. The six skin centroids are still learned from
  the voted portrait grade. Each valid pixel carries its timing through the added
  four clocks. The first four rows and first ten columns use the base grade while
  the neighbourhood fills.
* `rgb_live_strand_continuity` follows a bright ridge vertically or up to two pixels
  diagonally from the preceding row. A 32-pixel strip must contain repeated light
  crests in multiple recent rows. The current balanced luminance limits the lift
  when the ridge crosses a dark gap. The pass uses the same learned neutral ramp
  and adds four clocks. Its descriptor RAM uses one word per column.
  A final registered stage smooths the query luminance within each color family.
  For a camera luminance change of at most 12 codes and a matte luminance change
  of at most 72, it blends three parts of the preceding row's filtered luminance
  with one part of the current query. At a boundary or on the first row, the
  current pixel starts a new history. This stage adds one clock and stores
  19 bits per column. Palette learning taps the stream upstream of both stages.
* The builder sends 30 RGB888 words through `centroid_lut_in` at addresses 60 down to 31.
  Slots 1–6 cover skin, 7–18 cover neutrals and 19–30 cover six chromatic families.
  Each populated bin uses its mean RGB. Bins with fewer than four samples use their style seed.
  Similar warm materials can enter the skin family.
* `rgb_kmeans_cluster_engine` instantiates `rgb_live_cluster` in this mode. It stages the
  complete table, then activates it on the next valid SOF. Building takes up to 300 clocks after EOF.
  If SOF arrives earlier, that frame uses the existing table. Reset uses the style seeds.
  The quantizer selects the nearest centroid by squared RGB distance within the pixel's family
  and carries candidate colours through the pipeline with the pixel. Addresses 60 down to 31
  on `k_ind_r` read back the active palette.
* The testbench repeats the capture for six frames to exercise balance and palette settling.
  It checks the stream markers and coordinates. On the final frame it reads all 30 active slots.
  The independent scoreboard reconstructs the palette from the **preceding** balanced frame
  and checks every output RGB against the nearest eligible centroid. The simulator log gives
  the six skin RGB values and the number of skin-class pixels assigned to each.

## Per-image six-tone matte at 960×540

The approved PIC4 profile is included in `profiles/pic4_beard_edge/`.
From the `rgb_kmeans_cluster_engine` folder run

```powershell
.\run_img1_img12.cmd --960x540 --adaptive-matte
```

The runner writes the filtered and balance BMPs to `results/960x540/matte_six/adaptive/`.
The original PIC4 JPEG is selected by SHA-256 and uses its calibrated palette,
eye regions and beard detail ROMs. With the default fixture balance setting it
keeps the camera-gain path. A replacement JPEG named PIC4 gets a fresh matte fit.

For each other image the testbench samples the balanced frame after the two
edge-aware smoothing passes. It fits six shadow-to-highlight slots to warm
samples and 24 centroids to the remaining scene colours. The skin gate uses
colour evidence, so similarly coloured materials can share those bands.
With little warm evidence it disables forced skin assignments. A narrow scene
may use fewer than 30 output colours. The matte class ROM uses word `8000`
to pass smoothed RGB into the classifier and `8001` through `8006` to select
a skin slot. Both the matte stage and the centroid loader receive the same
palette. Fitting runs on the host once per image. The existing fixed-profile
commands remain available.

## PIC4 six-tone matte profile

Extract the supplied `PIC4_six_tone_matte_profile.zip` in the project directory (`rgb_kmeans_cluster_engine`). It installs the two fitted coefficient files under `rtl/matte/`. Then run these two fixtures to reproduce the 960×540 comparison. The same ROMs process both photos. The camera-gain profile routes the diagnostic tap before the matte stage.

```cmd
run.cmd PIC4 --960x540 --matte-six
run.cmd PIC5 --960x540 --matte-six
```

Each run writes `PICn_image_balance.bmp` and `PICn_filtered.bmp` in `results/960x540/matte_six/`. Other runs use their existing palettes and paths. For hardware, enable `G_MATTE_SIX` on `rgb_stream` and select `G_PRESERVE_CAMERA_GAIN=1` for this IMX477 capture configuration.

| Stage | Implementation | Function |
| --- | --- | --- |
| Camera balance | Existing `rgb_image_balance` | Feeds the existing balance output and the matte processing branch. |
| Edge-aware surfaces | `rgb_matte_surface_pass` inside `rgb_matte_preconditioner` | Two cascaded 3×3 windows have a combined 5×5 footprint. Each pass averages the center with axial neighbors whose maximum channel difference is at most 16. Rejected taps repeat the center. |
| Six skin tones and regional colors | Grade ROM in `rgb_matte_preconditioner` | Smoothed luminance, R−G and G−B address a 32×32×32 table. A skin entry emits the exact RGB888 color in slot 1–6. An ordinary entry emits an expanded RGB555 search color for the classifier. Coordinates and photo names do not enter the mapping. |
| Palette loading | `rgb_frame_palette_builder` | Supplies a prepared table to bank 2 using `centroid_lut_in`. The testbench instantiates this loader and checks readback of every entry. |
| Classification | Existing `rgb_kmeans_cluster_engine` | Compares each conditioned RGB pixel with 30 entries and emits the winning color. The mode uses one fixed palette for the entire frame. |

Slots 1 through 6 hold the skin entries in order from deep shadow to highlight. The other 24 entries cover clothing, hair, eyes, beard, lips and background. Skin classification uses color and local surface evidence. A warm object with similar color can select a skin entry.

Include `rtl/matte/matte_class_map.hex` and `rtl/matte/matte_palette.hex` as memory initialization files when enabling this profile. The 32,768 × 16 grade ROM uses 64 KiB of coefficients. The palette supplied to the classifier must match the 30-word palette used by the matte stage. On a live stream, drain the classifier, hold the palette source stable, set `centroid_lut_select=16` and let the loader finish before admitting the next frame. Bank 2 changes during individual writes. The loader repeats the final write and asserts `palette_ready` when the table is installed.

### Eye-white correction for the six-tone profile

Extract `PIC4_PIC5_eye_regions_v2_profile.zip` into the project directory, then run the same two commands.

```cmd
run.cmd PIC4 --960x540 --matte-six --eye-whites
run.cmd PIC5 --960x540 --matte-six --eye-whites
```

The ZIP contains the existing palette and grade plus the eye-region calibration for the two supplied photographs. The testbench identifies each calibration by the input JPEG's SHA-256 digest. A replacement image with different framing receives no correction until it has matching region metadata. Each run writes its captures under `results/960x540/matte_six/eye_whites/`. Running the earlier `--matte-six` command by itself reproduces the earlier matte output.

PIC4 uses up to four calibrated contours. Each contour follows the visible sclera between the upper and lower lids and has its own highlight limit. PIC5 uses its existing rectangular calibration. The camera-balance tap, fixed palette and six skin entries work the same way in both cases.

For live use, supply current eye positions at the matte input's valid start of frame. The RTL samples the controls at that boundary. `cfg_eye_enable` enables correction. The four bits of `cfg_eye_curve_mask` select active contours, and corresponding bits of `cfg_eye_curve_cap` reduce highlight strength. Each 160-bit `cfg_eyeN_curve` contains ten 16-bit pixel coordinates, most significant first. The first two words specify the top and bottom row. Four left/right pairs specify horizontal bounds at equally spaced heights. All endpoints are inclusive. The RTL interpolates between those heights. With the curve mask zero, the existing `cfg_eyeN_box` ports accept left, top, exclusive right and exclusive bottom as four 16-bit words. Eye tracking or another upstream source must supply geometry for a moving subject.

The eye calibration JSON retains the legacy `inputs` table of rectangles and adds an optional `apertures` table keyed by the source JPEG digest. Each contour record consists of the ten coordinates above, a 0 or 1 shade cap, and an optional 0 or 1 warm-rim flag. Each bit of `cfg_eye_warm_mask` enables two adjustments for its contour. The upper two-thirds cap the brightest neutral at palette slot 16. In the lower third, a source pixel near the rim with R−G of at least 12 can select a warm shade from slots 25–27. Omitting the flag sets it to zero. A matching contour set takes precedence over rectangles. The runner scales coordinates from `calibration_size` to the selected raster and passes the same geometry to the RTL and the independent pixel model. The contour-capable hardware adds two pipeline clocks compared with the rectangular-only revision. Valid, SOF, EOL and EOF remain aligned in all modes.

An optional `irises` table maps the same JPEG digest to up to four half-open [left, top, right, bottom] iris boxes, using the calibration raster. The runner uses this table only when the image has active contours. In that mode, `cfg_eye_glint_enable` allows source highlights within the specified irises to select neutral colors from the current palette. The box ports carry the iris locations. A dark, near-neutral pixel must be brighter than its horizontal surroundings and form a local peak across opposing diagonal samples. The iris box limits the search. Omitting `irises` disables catchlight recovery.

### PIC4 lower lids and eye-white edges

Run the calibrated PIC4 capture from the project directory.

```cmd
run.cmd PIC4 --960x540 --adaptive-matte
```

PIC4 uses three scleral contours in `profiles/pic4_beard_edge/eye_regions.json`. Each contour defines a narrow region along the white and a wider region below the lid. Local luminance, chroma and neighboring samples select colors from the existing 30-slot palette in those regions. The protected core of the white and the iris highlight detector keep their original grading. Moving subjects require current contour coordinates.

For PIC4 at 2048×1152, run `run.cmd PIC4 --2048x1152 --adaptive-matte`. The runner looks up native scleral landmarks by the input JPEG digest and output raster in the optional `native_apertures` table. These coordinates place the lower-lid shading at the full-resolution reference boundaries. Other rasters use the scaled contours. The iris boxes continue to use the profile calibration size.

PIC4 also has an eye-shading calibration fitted to its 2048×1152 balanced capture. At this resolution the surface-detail tree uses full-resolution samples to select the shadows below the lids and the colors at the eye-white rims. All colors come from the same 30-entry palette, including the original six skin tones.

With active eye contours and surface-detail mode enabled, the runner looks for `eye_shading/<width>x<height>/<input JPEG SHA-256>.hex` inside the profile. It loads those pages into temporary ROM banks for both the RTL and the comparison model. A missing calibration uses the profile's default banks. The file has one line of hexadecimal words for each stage from 8 through 20, in ascending address order. To generate this file from a registered image pair, use the calibration command below with `--pages-only` and a new output filename in place of the output directory.

The 960×540 PIC4 pages use the `contour-offsets-v1` header. The runner sets bit 24 of the detail ROM root for this mode. Below a tracked eye-white rim, the shading neighborhood extends one lobe height on either side and three quarters of a height below its last row. Features 45 and 46 are signed pixel offsets from the leftmost middle knot and the bottom row of the selected lobe. The lower-lid band takes priority where lobes overlap. The lowest descriptor index breaks a tie. Each offset saturates to the signed ten-bit range. The tree combines these offsets with local color and luminance to follow the shadow along the lid using existing palette entries.

Use `--contour-offsets` with the eye-shading fitter to enable this mode. Headerless page files use the original neighborhood. For a hardware build, use the staged ROM banks with the matching RTL.

The detail ROM root uses bit 25 to enable eye shading. When set, banks 8 through 20 append a page with `2^min(level-8, 8)` words after the normal data. A pixel inside a calibrated region enters the first eye page at address zero, and subsequent child pointers are relative to each page. Feature 44 carries the region type (0 outside, 1 near the white, 2 at the lower lid). The same pipeline stages read the ordinary tree elsewhere. Profiles with bit 25 clear use the original ROM lengths.

To calibrate a new profile from a registered image pair, pass the original input JPEG, its balanced capture, the reference artwork, the existing profile directory and a new output directory.

```cmd
python -m tools.fit_eye_shading images/PIC4.JPG results/960x540/matte_six/adaptive/PIC4_image_balance.bmp path/to/PIC4_filtered.jpg profiles/pic4_beard_edge pic4_eye_refit
```

### Full-frame surface grade

Extract `PIC4_surface_grade_profile.zip` into this project directory. To render the full-frame PIC4 refinement with six skin tones and the calibrated eyes, run

```cmd
run.cmd PIC4 --960x540 --matte-six --eye-whites --surface-grade
```

The result goes under `results/960x540/matte_six/eye_whites/surface_grade/`. For hardware, set `G_SURFACE_GRADE=1` with the matte branch enabled and include `matte_surface.hex` as an initialization file. The optional table has 262,144 five-bit entries. Each entry selects one of the existing 30 palette slots, with zero selecting the original grade. The grade uses edge-limited horizontal and vertical RGB averages and a slower luminance average. Two pixels with similar color can select different shades according to their brightness relative to the surrounding surface. The calibrated eye regions continue to use their dedicated processing.

To generate the additional lookup table, run `python tools/fit_surface_palette.py balanced.bmp reference.webp rtl/matte/matte_palette.hex rtl/matte/matte_surface.hex` with an aligned image pair. The calibration excludes every fifth spatial tile. Simulations use the resulting table and the incoming camera pixels.

### Multiscale surface bands

Extract `PIC4_surface_bands_v2_profile.zip` into this project directory. To use the multiscale selector with the six-tone palette and calibrated eyes, run

```cmd
run.cmd PIC4 --960x540 --matte-six --eye-whites --surface-bands
```

The capture is written under `results/960x540/matte_six/eye_whites/surface_bands/`. The selector compares a pixel's color with edge-limited RGB averages, broader regional averages, and the average horizontal luma change. It also compares color along the current scan line with color over a wider area of preceding rows. These six additional luminance and chroma features share the existing fifteen decision stages. This helps distinguish fine facial hair from a dark surface of similar color. Each output comes from the programmed 30-color palette. Configured eye surrounds and accepted scleral candidates retain their eye processing.

For hardware, set `G_SURFACE_GRADE=2` with `G_MATTE_SIX=true`. Include the sixteen `surface_bands_00.hex` through `surface_bands_15.hex` initialization files in the hardware project. Separate ROM banks pipeline fifteen binary decisions at one pixel per clock. An internal word uses bits 14–10 for the feature selector and bits 9–0 for the biased threshold. Earlier surface-band ROMs remain compatible because their selector indices and thresholds retain their original meaning. A 3×3 window then selects the middle-luminance color horizontally and vertically, suppressing isolated color fragments. Frame markers track the additional pipeline and line-buffer delay. Mode 1 selects the earlier surface grade. Mode 0 selects the original matte path.

The ROMs can be regenerated from the matching balanced BMP, aligned artwork and palette with `python tools/fit_surface_bands.py balanced.bmp reference.webp rtl/matte/matte_palette.hex profile_dir`. Calibration uses scikit-learn and excludes every fifth 32×32 tile. Inference requires only incoming RGB, line history and initialized ROMs.

### Fine surface detail

Extract `PIC4_chin_strands_profile.zip` in the project directory and run

```cmd
run.cmd PIC4 --960x540 --matte-six --eye-whites --surface-detail
```

The capture is written to `results/960x540/matte_six/eye_whites/surface_detail/PIC4_filtered.bmp`. The selector compares local luminance and chroma with the broader surface. During calibration, palette candidates are scored on RGB and on the red–green versus green–blue difference. That extra comparison helps separate a rosy accent from a brown skin band at similar brightness. The camera balance, six skin entries and eye processing use the existing matte profile.

For hardware, select `G_MATTE_SIX=true` and `G_SURFACE_GRADE=3`, supply the matte palette on `centroid_lut_in` and include the 21 `surface_detail_00.hex` through `surface_detail_20.hex` files. Each decision stage reads one ROM bank. The base tree uses at most 4,096 words per bank. An enabled eye-shading page adds up to 256 words per bank from level 8 onward. An early leaf carries its palette slot through the remaining stages. The selector takes 20 clocks from the spatial tap and accepts one pixel per clock. The existing eye bypass is aligned to the same latency.

The strand-sensitive profile compares luminance on opposite sides of a sample along four directions using the previous five lines and four columns. This helps distinguish a narrow light strand from a uniformly bright patch. Bit 27 of an internal ROM word extends the feature selector. The previous detail ROMs have this bit clear and retain their original selections and pipeline latency.

To refit this profile at its calibration size, run

```cmd
python tools/fit_surface_bands.py --detail --strand-focus calibration/PIC4_chin_focus_960x540.png balanced.bmp reference.webp rtl/matte/matte_palette.hex profile_dir
```

The optional grayscale mask increases the fitting weight of the selected material. The fitter emphasizes differences between light strands and their darker neighbors. It excludes the same 32×32 reference tiles from fitting and from the reference luminance average. The mask is used only for calibration. In live processing, incoming color and line history drive each palette decision. Omitting `--strand-focus` reproduces the earlier detail fitting procedure.

### Lower-right beard detail

From the project directory, run with the checked-in beard-edge profile

```cmd
run.cmd PIC4 --960x540 --matte-six --eye-whites --surface-detail --matte-profile-dir profiles/pic4_beard_edge
```

The profile supplies the six skin colors, a warm gray for strand tips, the eye calibration and the decision tables. The runner loads all matte assets from the selected directory. It saves this render under `results/960x540/matte_six/eye_whites/surface_detail/pic4_beard_edge/`. The existing 20-stage detail selector consumes the tables at its usual latency. To use these coefficients in hardware, load the profile's ROM files and supply its palette on `centroid_lut_in`.

### Reproducing the PIC4 comparison

Supply the original six-tone PIC4 artwork as the comparison reference. The checker resizes it to the captured raster and measures all pixels plus fixed face, hand and wall patches. From this directory, run:

```cmd
python tools/check_matte_six.py results/960x540/matte_six/PIC4_filtered.bmp path/to/PIC4_filtered.webp rtl/matte/matte_palette.hex
```

The offline fitter uses SciPy. To reproduce the ROMs in a separate directory:

```cmd
python tools/fit_matte_grade.py results/960x540/matte_six/PIC4_image_balance.bmp path/to/PIC4_filtered.webp --output refit
```

PIC4 at 960×540 measured 11.11 mean absolute RGB error on an 8-bit scale (10.75 on tiles withheld from grade fitting). For comparison, classifying the same balanced frame directly with the previous PIC4 palette gives 46.79 in the software classifier model. Substituting the six-tone palette alone gives 46.33. The forehead and palm reach the intended tone family with the grade enabled. Some beard, jacket and shadow boundaries remain finer and more fragmented than in the artwork. PIC5 uses the same profile as a transfer test; it has no paired target in this regression.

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

## IMX477 captures with the intended digital gain

PIC4 and PIC5 were captured with the intended sensor gains. The testbench selects the camera profile for those two supplied fixtures. In hardware, set the elaboration generic `G_PRESERVE_CAMERA_GAIN => 1` on `rgb_stream` for an already balanced RGB stream. The default of 0 retains the adaptive profile. The hardware has no dependency on the image name. The runner accepts `--balance-profile camera` and `--balance-profile adaptive` for explicit comparisons or replacement input files.

| Camera-profile stages | Settings | Purpose |
| --- | --- | --- |
| 01, 03–07, 09 | Pedestal, AWB, AE, histogram stretch, gamma and saturation pass RGB through. The CCM is identity. | Keep the recorded channel ratios and tone scale. |
| 02 | Defect threshold 40, joint RGB threshold 12, strength 8/16 | Suppress outliers without averaging across a strong color edge. |
| 08 | Detail 0, equalization 2/16, midpoint 128, limit ±6 | Gently adjust regional brightness. Add the same offset to R, G and B. |
| 10 | Two bilateral passes, range shift 3, ordinary bilateral RGB output | Smooth small variations while preserving the recorded color order on skin, clothing and walls. |

Run the two priority images from this folder:

```cmd
run.cmd PIC4 --no-clustering --960x540
run.cmd PIC5 --no-clustering --960x540
```

At 960×540, mean absolute error in the two channel differences R−G and G−B, relative to the resized camera JPEG, fell from 13.36 to 1.01 codes for PIC4 and from 15.49 to 1.09 for PIC5. On the upper-right wall patch (x=690–899, y=30–114), the errors fell from 25.10 to 1.26 and from 24.70 to 1.26 respectively. The camera JPEG is the color reference for these two captures. After generating all eight regression captures at this size, run `python tools/check_pic1_surface_balance.py --series --camera-images images` to check PIC1's reference, highlights, PIC4/PIC5 camera color and the PIC10 baseline.

## Adaptive profile pixel path

| Stage | Processing module | Function and wrapper settings |
| --- | --- | --- |
| 01 | `rgb_black_level_pedestal_removal` | Remove a common dark offset and rescale. Measure the lower 1/1024 of each channel, link the channels to the lowest estimate and cap the offset at 64. The active estimate also selects the color profile at SOF. |
| 02 | `rgb_bad_pixel_correction_noise_reduction` | Clamp isolated outliers in a 3×3 window at threshold 40. Include a neighbor in the sigma mean when all three channel differences are ≤12. Blend at 8/16. |
| 03 | `rgb_colour_balance` | Estimate red and blue gains from near-gray pixels with a gray-world fallback. Green is the gain reference. |
| 04 | `rgb_colour_correction_colour_matrix` | Select the identity matrix. Sensor-specific crosstalk correction requires a measured matrix. |
| 05 | `rgb_exposure_balance_automatic_exposure_digital_gain` | Target center-weighted mean luma 110 and highlight level 235. Bound gain to 0.5–4×. |
| 06 | `rgb_contrast_balance_histogram` | Stretch using the frame histogram at 8/16 strength, minimum span 64, maximum stretch 3×. Its RGB output feeds both tone paths. |
| 07 | `rgb_gamma_tone_curve` | Apply the linked cartoon tone curve on the original path. |
| 08 | `rgb_local_contrast` | Adjust local contrast on a 16×8 grid on the original path. Detail 6, equalization 4, midpoint 128, adjustment limit 32. The reference path also reads interpolated tile luma and red-minus-blue color. |
| 09 | `rgb_saturation_balance` | On the original path target saturation 45 with gains 0.75–1.5×, shadow-chroma taper and skin protection. The alternative reference grade replaces the combined output of stages 07–09. |
| 10 | `rgb_edge_preserving_smoothing` | Run three 3×3 bilateral passes, range shift 3. Send the ordinary bilateral RGB for reference-graded frames. On the original path, `GREEN_SURFACES` enables the existing local channel-order correction. |

Set `G_WIDTH` and `G_HEIGHT` to the active raster. The VHDL wrapper takes RGB888 from bits 9:2 of each incoming 10-bit channel. It presents corrected RGB in the same bit positions to the engine and on the diagnostic output `corrected_rgb`. Valid can pause between pixels. SOF accompanies the first valid pixel and EOL the last valid pixel of each line. Each stage forwards valid, SOF and EOL alongside its output pixel. The spatial filters replicate the image borders and drain the last row. EOF and raster coordinates are derived from the emitted stream after the last bilateral pass. Digital gains latch on a frame boundary.

## Reference color balance

PIC1's previous output lost weak color along the forehead and chin and drove the bright nose nearly white. Moving the calibration tap to the histogram-stage output preserves channel differences before the original tone curve, local contrast and shadow saturation act on them. The final three bilateral filters still smooth noise. The reference path takes their RGB directly so that warm chair and jacket colors in the approved BMP survive the surface correction.

The base transfer in `rgb_reference_grade.sv` has 17 luminance knots and nine knots on each of the R−G and G−B axes. A second table corrects the base result using current pixel luma, neighborhood luma and neighborhood R−B. It can lift the chin shadow while keeping a chair or jacket of similar pixel brightness a different color. Each regional channel correction is bounded to ±24 RGB codes. Both paths feed the existing three bilateral passes.

Stage 8 measures luma and encoded R−B from tone-curve RGB on the same 16×8 grid. Both statistics share pixel counts, bank selection, division timing and tile coordinates. Only complete maps are published at valid SOF. Interpolation between tile centers produces a smooth correction across tile boundaries. The base transfer operates alone until a complete map is available. A rapid scene change can briefly use the preceding scene's map.

`rgb_tetrahedral_lut.sv` implements the six-clock interpolation shared by both tables. `reference_balance.hex` has 1,377 RGB entries and `regional_balance.hex` has 2,601. Together they contain 11,934 bytes of coefficients. The two lookups run in parallel at one pixel per clock. Their RGB output still aligns with the 12-clock stages 07–09 path, including pixel-valid gaps.

At a valid input SOF, the active linked black pedestal selects the profile. An estimate ≥12 selects the calibrated path, ≤6 selects the original path, and intermediate estimates retain the last selection. The power-on selection is the original path. This is a scene statistic. A new scene with a similar pedestal can select the same grade. The selector uses neither a photo identifier nor pixel coordinates. Set `REFERENCE_BALANCE=0` on `rgb_image_balance` or `preprocess_raw` to use the original path throughout.

### Prior adaptive profile results

Verilator 5.38 ran six frames per photo at **960×540, 1920×1080 and 2048×1152**. All 24 captured frames matched the fixed-point model byte for byte. PIC10 matched the previous RTL pixel for pixel at each size. The table compares the regional refinement with commit `ba1780888a212531f7e5a6ce44df61fb16f0fbda`. Errors are mean absolute differences per channel on a 0–255 scale.

| PIC1 at 2048×1152 | Previous RTL | Refined RTL |
| --- | ---: | ---: |
| Whole-frame RGB error | 6.49 | 4.96 |
| RGB error on tiles excluded from both fits | 6.91 | 5.30 |
| Temple and hairline RGB error | 10.36 | 9.03 |
| Forehead RGB error | 5.46 | 5.01 |
| Chin RGB error | 8.84 | 4.79 |
| Chair RGB error | 7.53 | 2.16 |
| Behind-chair RGB error | 3.68 | 1.68 |
| Jacket RGB error | 6.70 | 5.92 |

The marked chin's median luma moved from 52.1 to 58.1 against 60.5 in the reference. The refined forehead measured 85.6 against 85.8. The largest measured difference remains in the temple crop, where the approved image has finer individual hair strands.

PIC2–PIC7 have no individual approved reference images. Their outputs were checked against the integer model, reviewed side by side and measured for near-clipped highlights. The proportion of full-frame pixels with any RGB channel ≥250 was below 0.01% on PIC3, PIC4, PIC5 and PIC7. On PIC2 it measured 0.042%, on PIC6 it measured 0.821%, and PIC10 retained 7.641%.

The runner writes each refined capture to `results/<width>x<height>/` when an explicit size is selected. To regenerate PIC1 and check it against the approved reference, run

```cmd
run.cmd --no-clustering --2048x1152
python tools/check_pic1_surface_balance.py results/2048x1152/PIC1_image_balance.bmp
```

Run `run_img1_img12.cmd --no-clustering --2048x1152` before adding `--series` to the checker. It then verifies the other seven captures in the same directory, including PIC10 against its previous RGB hash. The checker accepts all three testbench sizes. On PIC1 it checks the full frame, withheld tiles and ten marked or representative regions.

The offline fitter starts with the prior color fit and jointly estimates a bounded update to those coefficients and the regional table. It withholds a fifth of the 64×64 spatial tiles from both steps, weights the marked regions, and regularizes neighboring coefficients. To reproduce both ROMs, install SciPy and run

```cmd
python tools/fit_reference_grade.py images/PIC1.JPG reference/PIC1_reference_balanced_2048x1152.bmp reference_balance_refit.hex --regional-output regional_balance_refit.hex
```

All ten standalone stage benches passed their raster and stream checks at 96×64 for six frames. `tb_rgb_reference_grade` checked 16,777,216 inputs for each table against the integer-model CRC. `tb_rgb_regional_tiles` checked both interpolated map components through startup, scene changes and valid gaps. `tb_rgb_reference_profile` checked profile switching and the regional correction bound over 140 streaming frames. KV260 synthesis, timing and live-camera behavior remain unverified.

## RTL source layout

| Path | Contents |
| --- | --- |
| `rtl/rgb_stream.vhd` | Top-level DUT, corrected-RGB diagnostic tap and centroid interface |
| `rtl/image_balance/` | `rgb_image_balance.sv`, the ten processing stages, shared window generator, reference grade and RGB transfer tables |
| `rtl/clustering/` | K-means engine, distance lanes, square root, LUT remapping and VHDL packages |

For Vivado, include `gamma_cartoon.hex`, `reference_balance.hex` and `regional_balance.hex` from `rtl/image_balance/` as memory initialization files. The simulator launcher stages all three in the working directory.

## Palettes and verification

`palettes/PIC1.hex` through `PIC12.hex` each hold 30 six-digit `RRGGBB` words. To refit them from the supplied JPEGs, run `python tools/generate_palettes.py`. The fitter applies the six-frame correction model before sampling colours. A downsampled histogram and weighted K-means estimate representative colours. Luminance bands and chroma reduction give the resulting palettes their cartoon appearance.

The VHDL testbench loads slots 1 through 30 through `centroid_lut_in` using write addresses 60 down to 31, then verifies all slots through readback. It checks frame markers and counts, compares the captured corrected RGB against the independent Python model, and calculates the expected palette colour from each corrected pixel. It follows the engine's integer-square-root distance and lowest-slot tie rule. Python writes the BMPs after the simulator reports `RTL_FRAME_PASS` and each requested capture has the expected byte count.

Questa runs the SystemVerilog stages and VHDL engine together. With `--simulator ghdl` or `--simulator nvc`, the runner also needs Verilator with timing support and its C++ build tools. It first simulates the SystemVerilog pipeline, then replays the captured RTL bytes into the VHDL classifier. A replay uses `G_PREPROCESSED_INPUT=true`. Leave this generic at its default of `false` for hardware and native mixed-language runs. The ordered hardware and testbench sources are listed in `sim/files.f`.
