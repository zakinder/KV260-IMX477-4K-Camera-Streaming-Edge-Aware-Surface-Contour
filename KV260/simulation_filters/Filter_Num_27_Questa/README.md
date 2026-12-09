# Filter 26 portrait reconstruction and stage trace

This is a Windows Questa simulation project for the 2048 × 1152, RGB10 AXI4-Stream filter. It includes the 12 original inputs, reference JPEGs, upstream baseline and texture expectations, the RTL and ROMs, and a self-checking testbench. The starting point is the Filter_Num_26_Questa folder in zakinder/KV260-IMX477-4K-Camera-Streaming-Edge-Aware-Surface-Contour at commit 12f11ebefc05010f1e6e6736654675316b523fa8.

## Run the project

Extract the whole ZIP to a writable directory. Open a Questa command prompt in the extracted project directory. Python 3.10+ and the Questa commands vsim, vlog, vlib and vmap must be on PATH. Install the Python dependencies once.

```cmd
python -m pip install -r requirements.txt
run_pic10_trace.cmd
```

The PIC10 launcher runs the revised RTL with deterministic random stalls, repeats it with continuous traffic, and checks every stage capture and output pixel for agreement between these two runs. To process all 12 images with the revised filter, run the following command.

```cmd
run_img1_img12.cmd
```

| Other run | Command |
|---|---|
| Baseline PIC10 for comparison | `run.cmd --pic 10 --baseline --trace` |
| Both chart regressions with stall checking | `run.cmd --pic 11 12 --check-stalls` |
| All 12 with zero artwork mismatches required | `run.cmd --all --require-artwork-exact` |
| Full portrait trace on a different image | `run.cmd --pic 8 --trace` |
| Linux with Verilator 5, Make and a C++20 compiler | `python sim/run_images.py --pic 10 --trace --check-stalls --sim verilator` |

## Read the results

- `results/PIC10_filtered.bmp` is the simulated AXI output. Only a completed capture is converted to BMP.
- `results/comparison.csv` scores the emitted RGB against the decoded artwork. `golden_comparison.csv` checks the bit-exact implementation expectation. For the revised portraits this expectation is calculated by applying the independent Python reconstruction to the upstream vote golden PNG. Chart expectations use the upstream PNG directly.
- `results/status.json` records the mode, run ID, picture scores, trace paths and completion status. Exit code 0 requires golden agreement. With the strict artwork flag, expected portrait differences return code 2. A failed simulation or preflight returns code 3.
- `results/traces/<run_id>/PIC10/stage_comparison.csv` gives exact pixels, RGB MAE, and counts of pixels recovered and lost relative to the preceding stage. Open classifier.png, median.png, vote.png and output.png in the same directory to inspect the four captured rasters. The trace is sampled on each stage's own accepted transfers. Each stage checks frame length, SOF and EOL. The report verifies classifier colors against the captured palette indices and the original vote against its mode-specific golden.
- `classifier.rgb`, `median.rgb`, `vote.rgb` and `output.rgb` contain interleaved 8-bit R,G,B in row-major order. At (x,y), the first byte is at 3 × (y × width + x). `index.u16le` contains one little-endian 16-bit word per pixel with a 14-bit index. With stall checking, the continuous replay also writes its intermediate captures under PIC10_continuous.
- Each run archives the previous generated BMPs and scorecards under `build/previous_results/`. Trace directories use unique run IDs. Run one regression at a time in a given project directory. `validation/` contains measurements taken before packaging.

## RTL changes

The default top-level parameter PORTRAIT_RECONSTRUCT enables a second 3×3 vote on the completed portrait vote raster. It uses the inner neighborhood from an edge-replicated matte_window5. A strict majority of at least five votes can replace the center when every channel is within 64 levels of the center. When the largest group has at most three votes and the center has at most two, each channel becomes floor((4 × center + north + south + east + west + 4) / 8). Other pixels keep the center. The arithmetic can produce RGB values outside the portrait palette.

The added window and five enabled vote cycles share backpressure with the outgoing stream. Chart pixels pass through the aligned center tap into the existing final chart JPEG stage. At width 2048 the extra line memory in this implementation is 4 × 2048 × 24 bits, or 24 KiB, plus tap and pipeline registers. FPGA timing and utilization require synthesis for the target.

The classifier tables are the original trained tables. This revision addresses local cleanup and adds simulation-only visibility into the classifier's registered palette address, median and vote. Every frame uses the same rule for its portrait profile. Reference data is used by the Python scoreboards after capture. The validation scores describe the supplied images, which were used during algorithm evaluation.

## Runtime-resolution chart RTL

Use `axis_chart_runtime` for the PIC11/PIC12 chart grade. It accepts the same
RGB10 AXI4-Stream packing as `axis_vector_matte`. Set the 16-bit
`active_width` and `active_height` alongside the first pixel and hold them
until its SOF handshake. The default maximum is 3840 × 2160. The core
backpressures the next SOF until the previous frame's final output transfer.
Zero or oversized dimensions hold the input SOF pending.

The chart path uses the original integer pregrade, both quality-100 block
transforms, range filter, chart quantizer and guided vote. It has no portrait
classifier or initialization-file dependencies. Line and stripe RAM store
incoming pixels. The shared window, codec and chart cleanup modules default
to fixed geometry for existing callers.

From this folder on Linux with Verilator 5, Make, a C++ compiler and Pillow,
run `python sim/run_runtime_charts.py`. It builds one DUT, streams PIC11 and
PIC12 with randomized downstream stalls, checks frame markers and compares
RGB bytes against both committed BMPs. The original Questa simulation
continues to instantiate `axis_vector_matte`.
