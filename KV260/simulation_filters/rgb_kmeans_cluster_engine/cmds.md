| Output wanted | Command |
|---|---|
| PIC1 only, both outputs at full resolution | `run.cmd --2048x1152` |
| PIC1–PIC12, both outputs | `run_img1_img12.cmd --960x540` |
| PIC1–PIC12, image balance only | `run_img1_img12.cmd --no-clustering --960x540` |
| PIC1–PIC12, clustering only | `run_img1_img12.cmd --no-image-balance --960x540` |