# Full-frame RTL validation

The 12 numbered BMPs were captured from the revised AXI output using Verilator 5, with 2048 × 1152 pixels per frame and randomized AXI input bubbles and output backpressure (seed 401). See verified.csv for per-image artwork scores and the baseline comparison. The separate continuous row records the PIC10 replay. The original vote golden plus the Python reconstruction produced zero pixel mismatches against RTL on all 12 frames.

| Artwork metric | Upstream baseline | Revised RTL |
|---|---:|---:|
| Ten portraits, exact pixels | 36.235453% | 36.254607% |
| Ten portraits, RGB8 MAE | 4.044731 | 4.038663 |
| PIC10, exact pixels | 14.530818% | 14.554893% |
| PIC10, RGB8 MAE | 6.648981 | 6.641274 |
| PIC11 and PIC12, exact pixels | 100% | 100% |

Each of the ten supplied portraits improved on both displayed metrics. The new stage yielded 4,519 additional exact portrait pixels in total. The checks cover simulation on the supplied images. Questa, synthesis, timing closure and board operation require separate runs.

PIC10_trace contains lossless views of the four RTL stages and their transition scorecard. The classifier produced 332,151 exact pixels. The original median and vote raised this to 342,825 exact pixels. The new reconstruction raised it to 343,393. This leaves 2,015,903 mismatched pixels in PIC10.
