# Rev3 correction in VFP 2.0

The VFP wrapper instantiates the signed 12-bit Rev3 correction core. Its two input samples are the primary demosaiced RGB10 camera pixel and the corresponding RGB8 output of the upstream Rev3 baseline filter. Both use the VFP video clock. The separate camera on video2 retains its existing connection.

The new baseline AXI4-Stream slave accepts one RGB888 word per pixel, with R in bits 23–16, SOF on TUSER and EOL on TLAST. Connect the baseline producer inside PS_VIDEO/RX_VIDEO to vfp_0/baseline. It must supply the same source frame and pixel order as ivideo and honor backpressure. Start the producer at the first frame selected for correction. The included block design has no upstream baseline producer and starts in camera bypass. The correction uses a serial anchor predictor and can stall for long intervals. Sustained live 4K capture requires throughput and buffering validation.

| AXI4-Lite byte address | Function |
|---|---|
| 0x00 | Read the IP revision |
| 0x4C | Read or write active geometry. Height occupies bits 31–16 and width occupies bits 15–0 |
| 0x50 | Write bit 0 to request Rev3 (1) or camera bypass (0). Read back the requested value |

Selection is sampled at camera SOF. A correction frame drains to both eligible output paths before the next camera frame advances. Rev3 requires the programmed geometry to match the synthesized frame dimensions, 3840×2160 in this board design. Other programmed geometries pass through. With correction selected the camera can wait for baseline SOF. A malformed camera/baseline marker pair is dropped and the core seeks a new frame. A reset can discard a partial frame. The old contour enable at 0x48 has no effect.

The full output uses RGB888. The secondary output keeps its existing GBR ordering and its 1920×1080 decimation for 4K input. The two VDMA ready signals can stall independently.

With the Vivado project open, refresh and regenerate the VFP IP using the project's `KV260/block_design/apply_contour_timing.tcl` script. Run the packaged `rev3_vfp_tb` testbench to check frame-boundary switching, baseline alignment, RGB/GBR output, independent stalls, and Rev3 golden pixels.
