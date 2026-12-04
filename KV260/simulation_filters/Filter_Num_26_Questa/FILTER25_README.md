# Filter_Num_25_Questa — complete Windows simulation project

The default DUT is the preferred Filter_Num_13 algorithm, unchanged from the functional RTL in Filter_Num_21 through Filter_Num_24. The finish-window CONTEXT_SPACING is 2 (9 x 9 footprint). All 12 inputs and 12 original references are byte-for-byte identical to the supplied Filter_Num_11 - old folder archive. The four ROMs and all other functional RTL are identical to that archive. The default testbench is the simpler Filter_Num_21 testbench (basic AXI protocol and frame checks plus RGB10 unused-bit check), not the later uncompiled stage-trace/SVA testbench. This is a clean simulation project, not a new image-quality algorithm.

## Run on Windows with Questa

1. Extract this ZIP completely into a writable folder. Do not run the CMD from inside the ZIP preview.
2. Ensure Python 3 (3.10+ recommended), NumPy and Pillow are installed. From Command Prompt, if necessary:

   ```cmd
   python -m pip install -r requirements.txt
   ```

   If you use the Python launcher instead: `py -3 -m pip install -r requirements.txt`.
3. Ensure `vsim`, `vlog`, `vlib` and `vmap` are on PATH. Open the Questa command prompt or add the executable directory of your installed Questa to PATH. The old project's transcript identifies Questa Sim-64 2024.1; this package follows its command-line workflow and does not bundle Questa or its license.
4. Open Command Prompt in the extracted project root and execute:

   ```cmd
   run_img1_img12.cmd
   ```

   You can also double-click the launcher if your normal Windows environment has Questa and Python on PATH. The launcher automatically changes to its own directory, including when the path contains spaces.

The default executes one seeded random-stall frame per picture (12 frames). Use `run_img1_img12.cmd --no-stalls` for continuous streaming, or `run_img1_img12.cmd --check-stalls` to simulate both schedules and verify identical captures (24 frames). For a quick single-image test, use `run_img1.cmd` or `run.cmd --pic 1 10 11 12` for three-profile smoke coverage. `run.cmd --pic 5 6` runs a subset in a fresh results set; prior outputs are archived, not merged. Do not run two launchers concurrently in the same folder.

## Folder structure

- `images/`: original PIC1 through PIC12 JPEGs, used as testbench input.
- `reference/`: original PIC1_filtered.jpg through PIC12_filtered.jpg, never passed to the DUT.
- `results/`: initially no BMPs; fresh PIC1_filtered.bmp through PIC12_filtered.bmp appear as each testbench run completes. Previous generated results are archived under `build/previous_results/<run_id>/` when a new run starts (including preflight failures).
- `rtl/`: 17 SystemVerilog files and 4 portrait decision/palette ROM files.
- `tb/`: default frame testbench and original JPEG test helpers.
- `build/`: clean at extraction except README. A new `build/questa/2048x1152/<run_id>/` contains `modelsim.ini`, the compiled `work` library, per-picture Questa transcript logs and waveform files (when produced). Temporary raw RGB stimulus/capture directories are created under build and cleaned by the driver. Old Windows compiled work files, stale locks and incomplete captures were deliberately excluded.
- `sim/`: `run_images.py` orchestration and `run.do` Questa Tcl macro.
- `golden/`: 12 frozen lossless PNG expectations from the independent software model. These are not actual RTL results and are not replacements for reference artwork.
- `calibration/`: original offline calibration sources; not executed during simulation.
- `evidence/`: software validation baseline and candidate diff.
- `simulate.py`: compile, simulator process, raw RGB/BMP conversion and numerical comparison helpers.
- `run_logged.py`: mirrors output to console and root `transcript.log`.

## Testbench and image pipeline

JPEG -> Python Pillow RGB888 decode -> temporary input.rgb -> testbench -> RGB10 AXI4-Stream DUT -> testbench output.rgb -> verified length -> lossless BMP. The testbench checks accepted input/output pixel count, SOF/EOL, unknown valid output, stable output during stalls, unused RGB10 bits, and timeout. The driver requires a successful simulator exit, an `RTL PASS` message with the expected dimensions/counts, no simulator error lines and exactly 7,077,888 captured bytes before accepting a BMP. The default configuration uses 2048 x 1152, PIC1 low-key (2), PIC2-10 portrait (0), PIC11-12 chart (1); JPEG_BLOCKS and MATCH_PREVIEW_RGB both enabled. References and goldens are used only by the software scoreboard, not as pixel stimulus or correction data.

## Output and scoreboards

The launcher compiles the source once per run, then runs the testbench separately for each selected image. Progress is printed on the console and in `transcript.log`. Per-image results are saved immediately; no need to wait for all images before looking at the first BMP. `results/status.json` records requested and completed pictures, hashes, status and errors. `results/comparison.csv` compares actual BMPs to original reference JPEGs. `results/golden_comparison.csv` compares actual BMPs to the separate algorithmic golden PNGs. Both CSVs update after each successful frame, with an ALL_COMPLETED aggregate row. A complete 12-frame run must produce twelve BMPs, each 2048 x 1152.

Exit code 0: all selected frames completed and exactly match the algorithmic goldens. Original artwork mismatches are reported but do not fail the default run. Exit code 2: all selected frames completed but golden agreement failed (or artwork agreement failed when `--require-artwork-exact` is set). Exit code 3: blocked, interrupted or failed execution; inspect status and logs. Golden differences do not stop later image runs. An actual simulation failure does stop the run to prevent reporting invalid captures as complete. The CMD wrapper preserves the process status. Keep `results`, root `transcript.log` and corresponding build logs when reporting issues.

## Known limitations

No fresh Questa simulation was run here because the tool is unavailable. The package has been inspected and the orchestration tested using a mock backend only. Actual candidate compilation, elaboration, simulation and chart regression still need to be completed on the user's laptop. The default testbench intentionally excludes the later unexecuted SVA/stage-trace monitors. There is no guarantee that the frozen golden images will match fresh RTL; JPEG decoding differences (Pillow/libjpeg versions) can also affect reproducibility. See evidence/original_provenance.json for the golden decoder versions. Original artwork agreement in the prior software experiment was 46.862878% across twelve images, not 100%. No reference replay or residual data is used. The goal of this package is to run real RTL and obtain honest output captures, not to artificially match the reference artwork.
