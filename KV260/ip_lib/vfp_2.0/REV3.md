# KV260 Rev3 camera startup

The Vitis mipi application selects Rev3 automatically at power-up. It writes 0x04800800 to VFP offset 0x4C (2048 columns by 1152 rows) and 1 to offset 0x50 before starting the camera. Frame processing runs from the foreground poll even with no terminal attached. DisplayPort uses the existing 1920×1080 viewport of the filtered capture.

## Data path

The block design routes the primary demosaic output to the new zz_rev3_dma S2MM channel. It continuously captures into a parked DDR store. Software switches parking between two stores and waits for a complete frame in the new store before accessing the old one. The processing system runs the frozen integer MatteStream baseline on that captured image. Adaptation uses previous processed frames and requires no per-scene settings or image ROM. The acquisition side may skip sensor frames while correction is busy.

The PS packs each original RGB10 pixel and its RGB888 baseline into one 64-bit word at the same pixel index. The one-frame MM2S channel replays those words into rev3_pair_split. The splitter retains each half until its VFP input accepts it and propagates the same SOF and EOL to both inputs. The DDR layout is camera R:G:B in [29:0] and baseline R:G:B in [55:32], with high bits and padding zero. The VFP correction produces RGB10 internally and sends the upper eight bits per channel through each board output with its required component order.

Two raw camera buffers and one packed replay buffer consume 36 MiB of PS DDR. The baseline object uses approximately 114.3 MiB of additional static workspace at the configured dimensions. The serial correction predictor is a throughput limit. At 300 MHz, 147,456 anchor predictions at roughly 72,754 cycles each take about 36 seconds per processed frame, before baseline processing and other stalls. Filtering starts autonomously, and the first visible result can take longer than this. This design samples the live camera at the filter's processing rate.

## Build and deploy with Vivado and Vitis 2022.1

1. Open the repository's KV260 Vivado project. Run the following in its Tcl console to upgrade VFP, add the paired DMA and splitter to the saved block design, validate wiring and regenerate targets.

   ```tcl
   source [file normalize [file join [get_property DIRECTORY [current_project]] .. block_design apply_contour_timing.tcl]]
   ```

2. Run synthesis and implementation. Check timing, utilization and block design messages, then generate the bitstream and export hardware with the bitstream. A fresh BD created by zusys_bd.tcl also sources the camera integration automatically.
3. Update the Vitis platform hardware specification to this XSA, regenerate the standalone BSP, and rebuild the platform and applications. The new mipi application requires the generated address macro for zz_rev3_dma. Both the managed workspace and auto-create application source contain the same baseline implementation.
4. Repackage the board's existing boot-image layout with the matching bitstream and rebuilt ELF files. Program the new boot image and power-cycle with UART disconnected. Observe the first filtered frame and then change the scene and wait for another processed frame.

## Simulation

The small cold-boot regression uses the synthesizable serial predictor, the splitter and the actual VFP. Compile the correction sources and VFP as in the existing VFP testbench, then analyze block_design/rev3_pair_split.vhd and tb/rev3_boot_tb.vhd with VHDL-2008. From the tb directory, run rev3_boot_tb with its default generics and rev3_boot8.bin. It checks the startup register writes, markers, pixel values on both video outputs and independent stalls. The binary fixture contains little-endian uint32 triples (camera RGB10, Vitis baseline RGB8, model output RGB10).

For whole-frame arithmetic simulation, analyze tb/anchor_batch_sim.vhd after the serial predictor in a separate simulation library. This collapses serial MAC cycles into equivalent integer operations. Pass width, height and the matching fixture path as generics to rev3_boot_tb. Keep that architecture outside the synthesis fileset.

The seven PIC4–PIC10 reference-frame checks cover 16,515,072 pixels. The Vitis baseline was compared with the frozen RGB8 fixtures, and the RTL pixel finishing stage was compared with golden RGB10 using reference neighbor anchors.

The full 2048×1152 PIC4 cold-start simulation used Vitis-produced pairs and the independent model’s first-frame output. With the accelerated predictor architecture, both VFP streams matched all 2,359,296 pixels at their output precision and all frame markers. The same startup test at 8×8 passed with the synthesizable predictor. These checks exclude the vendor DMA IP, board timing and physical sensor.
