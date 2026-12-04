# Filter_Num_13 — reproducible portrait optimization candidate

Status: Python raster model validated against all ten saved portrait BMPs (23,592,960 pixels; zero differences). New candidate evaluated in Python only. No new HDL simulation or synthesis performed. The original Filter_Num_12 archive, its reference JPEGs, and saved results are required. Do not replace the original baseline images or references.

## Contents
- `golden_portrait.py`: raster-level emulator of the 45 features, generated SystemVerilog decision tree, three refinement ROMs, palette ROM, median and vote. Imports the original project's feature functions. Inference uses source pixels and fixed calibrated ROMs, not target images. Targets enter scoring only.
- `results/scorecard.csv`: 80 full-resolution measurements (10 images x 8 variants, including saved and emulated baseline). `exact_vs_saved_pct` compares a candidate with the old RTL, not the target.
- `results/summary.csv`: arithmetic means across equally sized portrait frames.
- `rtl/axis_vector_matte.sv`: drop-in candidate top, based on original source with only finish_window CONTEXT_SPACING changed from 3 to 2.
- `filter13.patch`: one-line unified diff.
- `examples/`: lossless PNG samples for PIC1 and PIC10, baseline and proposed Python output; CSV.

## Run from a command prompt
Extract the original zip and this research kit into adjacent directories. Examples below assume the research kit folder is `Filter_Num_13_research` and original folder `Filter_Num_12`. Install dependencies:

```
python -m pip install numpy Pillow scipy scikit-learn threadpoolctl numba
```

From the common parent directory:

```
python Filter_Num_13_research/golden_portrait.py Filter_Num_12 --denoise --out model_validation
python Filter_Num_13_research/golden_portrait.py Filter_Num_12 --candidate-only --save-images --out candidate_python
```

The first command reproduces all experiment rows. The second generates predicted candidate PNGs for all ten portraits. The emulator is a raster algorithm model, not a cycle-accurate bus/timing simulation. Original calibration code and ROMs are required. PIC1 uses the low-key profile, PIC2–10 use general portrait. Chart paths are outside this model.

## Candidate HDL regression
Make a copy of the original project named `Filter_Num_13`. Replace only `Filter_Num_13/rtl/axis_vector_matte.sv` with the supplied candidate. Keep original `results/` untouched. Do not reuse build libraries from the baseline; delete the copied `build/` directory before compiling. In the copied project directory (Questa tools on PATH):

```
python simulate.py --pic 11 12 --sim questa --check-stalls --require-exact --results candidate_chart
python simulate.py --pic 1 2 3 4 5 6 7 8 9 10 --sim questa --check-stalls --results candidate_portrait
```

From the parent directory, validate actual candidate against candidate software model:

```
python Filter_Num_13_research/golden_portrait.py Filter_Num_12 --candidate-only --candidate-results Filter_Num_13/candidate_portrait --out candidate_scoreboard
```

Exit code 2 indicates a mismatch between the predicted candidate and a fresh HDL capture. This check stops on the first such mismatch. A valid candidate must also maintain 100% chart agreement and pixel-identical stalled/unstalled streams. Confirm synthesis, resource use, timing and all frame control assertions. The reduced shared finish-window radius changes buffering even for charts; chart arithmetic is unchanged but exact output must be checked.

## Findings and limitations
9x9 footprint (spacing 2) achieves MAE 4.044731 vs baseline 4.115149, a 1.71% reduction, and exact RGB coverage 36.235453% vs 36.034440%. All ten gain exact RGB coverage; PIC2 and PIC5 have slightly higher MAE. The 5x5 footprint has higher exact RGB but worse mean MAE than 9x9. Gate 12 / shift 2 with the old ROM increases MAE on all ten; retraining could change this outcome. The ten supplied portraits were used to fit original ROMs, and the spacing was selected on them. These are fixture scores, not independent generalization estimates. Exact reproduction of enlarged model-generated target artwork remains unresolved. Further improvements should evaluate feature retraining, spatial alignment, and independent held-out portrait sets before additional RTL revisions. Reference targets are never replaced.
