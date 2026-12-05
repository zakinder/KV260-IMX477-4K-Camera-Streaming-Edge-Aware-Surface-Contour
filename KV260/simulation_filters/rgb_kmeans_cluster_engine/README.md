# RGB K-means cluster engine

This project runs the six VHDL files from `Source_Files.zip` on PIC1 through PIC12. Each photo has its own 30-color cartoon palette. The top-level testbench programs that palette through `centroid_lut_in`, streams the source pixels through the engine, and captures the output as a 24-bit BMP.

![The twelve filtered images, each with its programmed palette](reference/PIC1_to_PIC12_cartoon_palettes.jpg)

## Run on Windows

Use Python 3.8 or later, Pillow, and a VHDL-2008 simulator. For Questa or ModelSim, put `vsim`, `vcom`, and `vlib` on PATH. If Pillow is missing, install it in the Python environment used by the launcher with `py -3 -m pip install "Pillow>=9.1"`.

From this project folder, run:

```cmd
run_img1_img12.cmd
```

Open `results\PIC1_filtered.bmp` through `results\PIC12_filtered.bmp`. Each is 2048 × 1152. The batch compiles the design once and processes the photos in numerical order. It prints progress every 128 output rows and saves the transcript under `results\logs\`. A failed check stops the batch and the previous successful BMP for that image stays available.

| To run | Command |
| --- | --- |
| PIC1 at full resolution | `run.cmd` |
| A particular image | `run.cmd images\PIC4.JPG` |
| All 12 at reduced resolution | `run_img1_img12.cmd --max-width 256` |
| All 12 with NVC | `python simulate.py --all --simulator nvc` |

Reduced-size outputs go under `results\preview_256\` for a 256-pixel-wide run. The default simulator preference is Questa/ModelSim, then NVC, then GHDL.

## Per-image color palettes

For example, `images/PIC4.JPG` uses `palettes/PIC4.hex` to produce `results/PIC4_filtered.bmp`. The same filename rule applies to the other eleven images. Each palette holds 30 lines of six hexadecimal digits in `RRGGBB` order. To tune one image manually, edit its hex file and rerun that image. To refit all twelve palettes from the JPEGs, run:

```cmd
python tools\generate_palettes.py
```

Palette fitting happens offline. A downsampled, median-filtered copy supplies a color histogram. Weighted K-means balances large surfaces against smaller color regions. The fitter groups luminance into 16-code bands, keeps near-neutral shades gray, and gently reduces chroma. It merges close colors and uses the freed slots for underrepresented shades. On narrow-gamut images it can use intermediate 8-code tones. PIC11 and PIC12 both retain black and white from the source test patterns. The RTL processes the decoded source pixels at their original resolution during a normal run.

## Testbench and LUT interface

1. The testbench selects direct RGB mode with `centroid_lut_select = 16`. For slots 1 through 30 it places each `RRGGBB` word on `centroid_lut_in` and sets `k_ind_w = 61 - slot` (addresses 60 down to 31). It repeats the final write for one clock to transfer the last shadow entry into the active bank, then checks all 30 entries through `centroid_lut_out`.
2. It sends the source RGB bytes in bits 9:2 of the three 10-bit channels. It drives `valid`, start of frame, end of line and end of frame, with one idle clock between scanlines.
3. For every output pixel it independently computes the expected palette entry. The engine compares the integer square roots of the RGB squared distances. If several slots have the same minimum integer distance, the lowest slot wins. The testbench also checks the frame markers and pixel count.
4. Python writes the BMP from the captured RTL output after the testbench reports `RTL_FRAME_PASS` and the raw byte count matches the frame dimensions.

| Location | Contents |
| --- | --- |
| `rtl/` | Original VHDL engine, distance lanes, square root, LUT remapping and packages |
| `tb/` | Image stimulus, palette loading and readback, pixel checker and output capture |
| `sim/files.f` | VHDL compile order, relative to this folder |
| `images/` | The same twelve JPEG files as `Filter_Num_1/images` and `Filter_Num_20/images` |
| `palettes/` | Independent LUT inputs `PIC1.hex` through `PIC12.hex` |
| `reference/` | Contact sheet of the filtered images and their programmed palettes |
| `tools/` | Deterministic palette generator |
| `results/` | Generated BMPs, preview runs and simulator logs |
