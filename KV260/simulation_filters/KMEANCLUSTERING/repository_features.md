# KMEANCLUSTERING — Repository Features

**Project:** KV260 IMX477 Camera Streaming — Edge-Aware Surface Contour  
**Branch:** `feature/vfp-rev3-correction`  
**Scope:** `KV260/simulation_filters/KMEANCLUSTERING`  
**RTL baseline:** [f8bf41f87e2e — global surface hue and fragmentation correction](https://github.com/zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour/commit/f8bf41f87e2edb7dde746679386836960fa740ad)

## 1. Overview

KMEANCLUSTERING is a VHDL-2008 image-processing and verification project. It contains separate RTL architectures for frame-based RGB K-means, live color-family clustering, adaptive palette feedback, classic surface filtering, and a single-pass global matte surface processor. It is developed for eventual KV260/IMX477 integration, but simulation and generic synthesis results are not evidence of board-level timing closure or live 4K operation.

**Design objective:** transform arbitrary camera scenes into coherent, edge-preserving, muted-matte painterly surfaces while retaining meaningful color families and reducing fragmented color patches.

| Feature | Responsibility | Availability |
| --- | --- | --- |
| RGB K-means clustering | Group pixels by nearest learned RGB centroid | Frame learner |
| Dynamic centroid learning | Initialize from image samples or host seeds, then perform Lloyd updates | Frame learner |
| Color quantization | Assign representative RGB colors to pixels | Frame, live, feedback, and surface paths |
| Global hue classification | Distinguish warm, neutral, red, yellow, green, cyan, blue, magenta | Global surface and live classifier |
| Edge-preserving smoothing | Smooth compatible neighbors without indiscriminate boundary blending | Surface paths; selected preprocessing modes |
| Muted-matte processing | Reduce chroma using representative matte colors | Global surface and calibrated grades |
| Painterly surfaces | Form larger, coherent flat color regions | Global and classic surface processing |
| Color patch consolidation | Reduce small isolated color assignments | Global surface |
| Spatial hysteresis | Favor compatible neighboring indices in flat regions | Global surface |
| Adaptive palette feedback | Update the palette using measured per-band statistics | Feedback path |
| Dynamic palette resizing | Merge or split bands based on occupancy and residual error | Feedback resize mode |
| Scene-change detection | Restore the profile palette after a large residual-error event | Feedback path |
| Temporal palette stabilization | Bound changes and activate complete palettes at frame boundaries | Feedback path |
| Calibrated portrait enhancement | Optional eye detail, skin tone and multiscale context | Legacy portrait path |
| Contour protection | Restrict smoothing and hysteresis across strong color changes | Global surface |
| AXI4-Stream flow control | Preserve accepted pixel order, markers and stall-safe output | Ready/valid surface and feedback paths |

## 2. Processing architectures

![Independent processing architectures](document/01_processing_architectures.svg)

*Figure 1 — Entry points and their principal RTL processors. The diagram shows separate paths, not a single integrated cascade.*

| Architecture | Entry point | Principal processor | Processing model |
| --- | --- | --- | --- |
| Frame-based K-means | [top_rgb_processing.vhd](rtl/top_rgb_processing.vhd) | [rgb_frame_kmeans.vhd](rtl/rgb_frame_kmeans/rgb_frame_kmeans.vhd) | Capture, train, quantize |
| Live RGB clustering | [top_live_cluster.vhd](rtl/top_live_cluster.vhd) | [rgb_live_cluster.vhd](rtl/rgb_live_cluster/rgb_live_cluster.vhd) | Streaming family-constrained nearest-palette assignment |
| Adaptive feedback | [top_palette_feedback.vhd](rtl/top_palette_feedback.vhd) | [feedback_quantizer.vhd](rtl/feedback_quantizer/feedback_quantizer.vhd) | Stream and measure; update next frame |
| Global matte surface | [surface_contour_select.vhd](rtl/muted_matte_painterly_smoothing_filter/surface_contour_select.vhd) | [axis_surface_global.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_surface_global.vhd) | Single-pass spatial filtering and quantization |
| Legacy profile engine | [rgb_kmeans_cluster_engine.vhd](rtl/Clustering/rgb_kmeans_cluster_engine.vhd) | Legacy LUT and remapping | Stored palette/profile path |

### 2.1 Frame-based clustering

The learner accepts a frame, initializes up to 30 active centroids, executes the configured number of Lloyd updates, and then emits quantized pixels. Image-derived seeds use up to 1,024 stratified samples, or the host can supply a complete RGB888 seed bank. Every captured pixel contributes to the cluster assignment and mean update on each pass. Exact squared Euclidean RGB distance ranks candidates; equal-distance ties select the lower slot. Empty clusters retain their previous centroid.

For RGB pixel `(R,G,B)` and candidate centroid `(Rc,Gc,Bc)`:

```text
distance_squared = (R - Rc)^2 + (G - Gc)^2 + (B - Bc)^2
centroid_next[channel] = rounded(sum of assigned channel values / population)
```

The final palette is fixed during emission, and the published palette remains readable while subsequent training is underway. Filters 1–3 receive external RGB; Filter 4 can select the classic, global, or legacy surface path before frame learning. Filter 4 defaults to the classic surface processor.

### 2.2 Live RGB clustering

The live path accepts a stream and its aligned color-family ID, compares against the corresponding palette entries and emits an assigned color. The live testbench supplies the family ID with `family(pixel)`. This is not iterative current-frame training; the integration must honor the live interface and supply family IDs aligned to RGB.

### 2.3 Global matte surface

The updated default `--surface-portrait` mode removes the image-specific first-row grade selection and the near-frontal eye detector from the normal surface processing path. It processes each scene using the same per-pixel and local-neighbor rules; no repeated frame or full-frame training is required.

## 3. Global surface RTL dataflow

![Global matte surface logical pipeline](document/02_global_surface_pipeline.svg)

*Figure 2 — Logical operations performed by the single-pass global core and its RGB10 wrapper. These are processing steps, not independently registered pipeline stages.*

| Step | Operation | RTL behavior |
| ---: | --- | --- |
| 1 | RGB10 ingress | Frame-synchronized selection; truncate to RGB888 |
| 2 | Local neighborhood | Read accepted left and upper source/smoothed colors |
| 3 | Edge-aware smoothing | Accept a neighbor only when raw RGB maximum channel difference is ≤24 and difference to its smoothed color is ≤32 |
| 4 | Hue classification | Classify eight families from RGB; clearly chromatic edge pixels use the raw color family |
| 5 | Tone quantization | Select the lowest luma error within the classified family |
| 6 | Spatial hysteresis | Reuse eligible same-family neighboring indices within eight luma codes of the best candidate; raw difference must be ≤12 |
| 7 | Palette output | Select one of 24 RGB888 colors; append two zero bits per channel for RGB10 |
| 8 | Flow control | Only advance state on valid/ready acceptance; maintain output and SOF/EOL under stalls |

Luma is the integer approximation `(R + 2G + B) / 4` used in the shared package. The global palette provides six warm, six neutral and two entries in each of the remaining six families.

![Exact global surface palette](document/03_global_matte_palette.svg)

*Figure 3 — Exact 24 RGB888 palette entries from the RTL. Labels are zero-based slot indices and hex RGB values.*

The 24 swatches are **fixed**. The observed scene determines which families and indices are used, but this path does not learn new centroids. It is distinct from the frame-based learner and from the 30-slot live/feedback profile interfaces.

### Memory and throughput

| Item | Logical state |
| --- | ---: |
| Raw upper RGB888 history | 24 bits/pixel-column |
| Smoothed upper RGB888 history | 24 bits/pixel-column |
| Upper palette index | 5 bits/pixel-column |
| Total line history | 53 bits/pixel-column |
| At width 2048 | 13,568 bytes (13.25 KiB) |

The core has one registered ready/valid output stage and can accept a pixel per clock when downstream is ready. The wrapper provides frame routing and control. Physical BRAM/LUTRAM mapping, critical path delay, clock frequency and sustained 4K capture throughput require targeted Vivado validation.

For comparison, the previous legacy eye-detail detector used a rolling RGB buffer of 1,032,192 bytes at width 2048, plus other histories. The new logical history is approximately 98.7% smaller than that buffer alone; this is not a measured FPGA utilization reduction.

## 4. Adaptive palette feedback and resizing

![Palette feedback flow and frame boundary](document/04_palette_feedback.svg)

*Figure 4 — The current feedback path uses a stable active palette for one frame and applies a complete shadow palette at the next accepted SOF.*

The controller accumulates per-band RGB sums, counts and residual errors during quantization. Eligible bands update toward an observed mean blended with the fixed or resized anchor. The fixed portrait profile moves each channel by one eighth of the difference and limits displacement to ±12 RGB codes from the anchor. Low-occupancy bands retain their current value.

If more than half the accepted pixels exceed squared RGB error 2304, the next palette and budget return to the profile defaults. Optional resizing merges or splits at most one pair per frame using the collected statistics. Resized palettes are limited by the native distinct-color budget. Complete shadow palettes activate on accepted SOF; the controller can backpressure between frames while the update is computed.

The supplied feedback testbench streams three frames through one DUT; the second and third contain identical color shifts to isolate feedback behavior. These are test stimuli, not a requirement to repeat a camera scene in production.

## 5. Classic and legacy surface processing

The classic surface route uses `pic2_filter_axis`, spatial window logic, surface passes, tonal contour processing and contour finish. It is the default preprocessing path for Filter 4.

The separate legacy portrait route uses `axis_portrait_eye_detail`, `axis_surface_portrait`, and `surface_matte_grade` to preserve the PIC1/PIC99 calibrated appearance. It uses the first-row olive/yellow scene test and paired-eye evidence. The grade and eye detection are image-domain calibrations with limitations for unusual scenes or head orientations.

| Selector generics | Selected implementation |
| --- | --- |
| `G_PORTRAIT=false` | Classic surface |
| `G_PORTRAIT=true, G_LEGACY_PORTRAIT=false` | Global matte surface |
| `G_PORTRAIT=true, G_LEGACY_PORTRAIT=true` | Legacy calibrated portrait |

At the frame-learner top level the corresponding generics are `G_SURFACE_PORTRAIT` and `G_SURFACE_LEGACY_PORTRAIT`. See [README.md](README.md) for full integration details.

## 6. RTL source map

| Source | Responsibility |
| --- | --- |
| [axis_window5.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_window5.vhd) | Spatial neighborhood/window generation |
| [axis_surface_pass.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_surface_pass.vhd) | Edge-aware surface smoothing |
| [axis_tone_contour.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_tone_contour.vhd) | Tonal and contour processing |
| [axis_contour_finish.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_contour_finish.vhd) | Contour refinement |
| [pic2_filter_axis.vhd](rtl/muted_matte_painterly_smoothing_filter/pic2_filter_axis.vhd) | Classic surface pipeline |
| [axis_portrait_eye_detail.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_portrait_eye_detail.vhd) | Legacy eye-region detail detection |
| [axis_surface_portrait.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_surface_portrait.vhd) | Legacy multiscale portrait processing |
| [surface_matte_grade.vhd](rtl/muted_matte_painterly_smoothing_filter/surface_matte_grade.vhd) | Calibrated matte grade and palette |
| [axis_surface_global.vhd](rtl/muted_matte_painterly_smoothing_filter/axis_surface_global.vhd) | Global hue-aware matte filtering and quantization |
| [surface_contour_select.vhd](rtl/muted_matte_painterly_smoothing_filter/surface_contour_select.vhd) | Frame routing, core selection, AXI wrapper |
| [rgb_frame_kmeans.vhd](rtl/rgb_frame_kmeans/rgb_frame_kmeans.vhd) | Frame capture, iterative centroid learning, palette assignment |
| [rgb_live_cluster.vhd](rtl/rgb_live_cluster/rgb_live_cluster.vhd) | Live family-constrained palette assignment |
| [feedback_quantizer.vhd](rtl/feedback_quantizer/feedback_quantizer.vhd) | Active and shadow palettes, quantization and statistics |
| [top_palette_feedback.vhd](rtl/top_palette_feedback.vhd) | Frame-level palette update controller |
| [rgb_cluster_core.vhd](rtl/Clustering/rgb_cluster_core.vhd) | Legacy clustering calculations |
| [dynamic_lut_remap.vhd](rtl/Clustering/dynamic_lut_remap.vhd) | Legacy LUT remapping |
| [square_root.vhd](rtl/Clustering/square_root.vhd) | Arithmetic support |
| [rgb_live_matte_pkg.vhd](rtl/shared/rgb_live_matte_pkg.vhd) | Shared live RGB types, classification and color helpers |
| [portrait_grade.vhd](rtl/shared/portrait_grade.vhd) | Shared portrait-grade function |
| [feedback_profiles.vhd](rtl/shared/feedback_profiles.vhd) | Feedback profiles and helpers |

## 7. Simulation commands

Run from the KMEANCLUSTERING directory. Windows uses Questa via `run.cmd`; Linux uses `sh sim/run.sh` with NVC. All source dependencies are listed in [sim/sources.txt](sim/sources.txt). Inputs are uncompressed 24-bit Windows BMPs with the expected headers and raster layout.

| Option | Processing mode | Default colors / bands |
| --- | --- | ---: |
| `--Filter1` | Portrait-preprocessed frame clustering | 24 |
| `--Filter2` | Natural frame clustering | 24 |
| `--Filter3` | Poster frame clustering | 9 |
| `--Filter4` | Surface-preprocessed frame clustering | 16 |
| `--FilterAll` | Execute four frame presets | Preset-dependent |
| `--surface-portrait` | Global matte surface | Up to 24 |
| `--surface-portrait-legacy` | Calibrated legacy portrait surface | 24-slot grade |
| `--live` | Live clustering with family IDs | Profile-dependent |
| `--feedback-portrait` | Temporal portrait palette feedback | 24 |
| `--feedback-rank` | Ordered-channel Extra Flat feedback | 5 distinct bands |
| `--feedback-resize` | Dynamic palette resizing | 24 → 23 → 24 in test |
| `--check-features` | Directed RTL feature regression | Not applicable |

```bat
run.cmd --surface-portrait --input images\PIC4.bmp
run.cmd --surface-portrait --input images\PIC5.bmp
run.cmd --surface-portrait --input images\PIC8.bmp
run.cmd --surface-portrait --input images\PIC12.bmp
run.cmd --check-features
```

```sh
sh sim/run.sh --surface-portrait --input images/PIC12.bmp
sh sim/run.sh --check-features
```

The default surface output is `results/<stem>_SurfacePortrait.bmp`. The previous checked-in BMPs are historical legacy outputs; regenerate them locally to obtain the corrected results. The legacy option writes `results/<stem>_SurfacePortraitLegacy.bmp`. Frame presets also accept configurable `--colors` (1–30) and `--passes`; the default is five Lloyd updates.

## 8. Actual verification results

The corrected global RTL was run using GHDL 5.0.1 on four 2048 × 1152 source images (2,359,296 pixels per frame). Source bubbles and output stalls were exercised by [tb_surface_portrait.vhd](tb/tb_surface_portrait.vhd). The image count, SOF/EOL alignment and stable stalled output checks passed.

![Actual input, previous RTL and corrected simulation results](document/07_actual_rtl_comparison.jpg)

*Figure 5 — Actual input and simulated output thumbnails, not generated artwork. All columns derive from 2048 × 1152 BMPs; displayed images are downscaled for documentation.*

| Image | New distinct colors | Legacy 4-connected regions | Global 4-connected regions | Region reduction | Tiny area before → after |
| --- | ---: | ---: | ---: | ---: | ---: |
| PIC4 | 21 | 48,932 | 6,910 | 85.9% | 2.483% → 0.281% |
| PIC5 | 21 | 66,781 | 15,525 | 76.8% | 3.432% → 0.609% |
| PIC8 | 23 | 43,744 | 11,367 | 74.0% | 2.239% → 0.466% |
| PIC12 | 24 | 6,482 | 2,114 | 67.4% | 0.325% → 0.094% |

![Measured fragmentation reduction](document/05_fragmentation_comparison.svg)

*Figure 6 — Counts of 4-connected equal-RGB regions. Tiny regions contain 1–4 pixels. Lower fragmentation is one useful measure, not proof of overall image or reference fidelity.*

For saturated green/blue-dominant input locations (RGB channel spread ≥40), the previous output retained no such locations. The new output retained this property at 99.9% of the source locations for PIC8 and 88.2% for PIC12. This is a color-family retention indicator, not exact hue fidelity.

| Verification area | Status |
| --- | --- |
| Four full-resolution surface simulations | PASS — GHDL |
| Eight hue families, two consecutive frames, source bubbles and stalls | PASS — [tb_surface_global](tb/tb_surface_global.vhd) |
| Existing K-means feature tests | PASS — [tb_kmeans_features](tb/tb_kmeans_features.vhd) |
| Frame bypass / classic surface route / bypass | PASS — [tb_surface_route](tb/tb_surface_route.vhd) |
| Feedback update, scene cut and deadband | PASS — [tb_feedback_cut](tb/tb_feedback_cut.vhd) |
| Global module generic GHDL synthesis, width 2048 | PASS — RTL synthesis, not device mapping |
| Windows Questa execution of updated revision | Not independently executed here |
| Vivado resource utilization, timing closure, live camera 4K | Not yet established |

## 9. Static versus live processing

| Capability | Frame K-means | Global surface | Adaptive feedback |
| --- | --- | --- | --- |
| Single pass of external input per frame | Yes, then internal frame replay | Yes | Yes |
| Full-frame storage | Required | No | No |
| Current-frame iterative centroid learning | Yes | No | No |
| Frame-to-frame palette adaptation | Host-assisted seeds | No | Yes |
| Dedicated edge-aware smoothing | Optional preprocessing | Yes | Optional preprocessing |
| Dedicated neighboring-label hysteresis | No | Yes | No |
| Hue-constrained quantization | Not inherent | Yes | Profile-dependent |
| Potential live use | Requires frame memory, bandwidth, scheduling | Streaming candidate | Streaming candidate with update gaps |
| Validated 4K board operation | No | No | No |

A 2048 × 1152 RGB888 frame store alone occupies 7,077,888 bytes (6.75 MiB). A live implementation of the frame learner would require suitable memory architecture and transfer scheduling. The global and feedback paths avoid a full-frame store, but real camera integration still needs buffering and timing verification.

## 10. Proposed next architecture — not yet implemented

![Proposed combined live adaptive pipeline](document/06_proposed_live_architecture.svg)

*Figure 7 — Proposed integration of global spatial processing with adaptive feedback; this is a design roadmap, not the current RTL hierarchy.*

The next development objective is to combine upstream RGB image balance, edge-aware smoothing, global hue classification, family-constrained adaptive quantization, and patch consolidation. Palette statistics from each accepted frame would update a shadow palette for the next frame. The first frame would use a deterministic starting palette, so a camera scene would not need to be repeated for an output.

The integration must preserve the current global processor's low-memory streaming behavior while validating hue identity across palette updates, contour retention, frame-boundary activation, reset behavior, AXI backpressure, scene changes and timing closure. The separate feedback and global paths are already present; their combined adaptive architecture remains future work.

## 11. Documentation assets

The [document/](document/) folder contains six SVG technical figures and one JPEG comparison of actual simulation results. The SVG palette is derived from the RTL constants. See the main [README.md](README.md) for setup, detailed host interfaces, feedback update rules and verification instructions.

