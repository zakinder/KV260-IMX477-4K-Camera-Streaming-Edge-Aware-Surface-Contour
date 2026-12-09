#!/usr/bin/env python3
"""Rev E: fix grey / muddy shadow skin (chin, under-jaw) on top of rev D.

Usage (from KV260/simulation_filters/Filter_Num_3, rev B, C and D applied):
    python apply_color_fix_revE.py
Keeps an axis_designer_grade.vhd.revD backup. Safe to re-run.

Diagnosis (PIC1 rev D result)
  * Chin    mean RGB  88, 81, 77  (R-G 7, G-B 3)   - skin drained to grey
  * Under-jaw mean    64, 62, 64  (R-G 2, G-B -2)  - fully neutral grey
  * Lit cheek         174,142,118 (R-G 31, G-B 24) - healthy
  * Output luma histogram has a spike at Y = 61 (155k pixels, ~3x neighbours)
Causes
  1. Grey protection (rev C) and skin detection used ABSOLUTE chroma (|R-G|,
     |G-B| < 16). In shadow, skin chroma shrinks with brightness, so dark
     skin was classified as grey and pulled up to 75% toward luma.
  2. The shadow-compression term neutral8 = (61-Y)*weight pulls low-chroma
     shadows onto Y = 61 (the histogram spike) - flat, muddy tone. The rev C
     change to a true-grey centre let more shadow skin qualify.
Fix
  * Normalise chroma by brightness: us = 128*u/max(Y,32), vs = 128*v/max(Y,32).
    Grey protection, skin detection and the shadow-compression weight now use
    us/vs, so dark skin keeps its hue.
  * Warm hues (R > G > B) are excluded from shadow compression.
  * Shadow compression strength halved to soften the Y = 61 plateau.
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev E)"
NAME = "axis_designer_grade.vhd"

EDITS = [
("    variable u7, v7, yb, fv, fu, kk : integer;  -- COLOR UPDATE (rev D)\n",
 "    variable u7, v7, yb, fv, fu, kk : integer;  -- COLOR UPDATE (rev D)\n"
 "    variable us, vs : integer;  -- COLOR UPDATE (rev E) luma-normalised chroma\n"),
("          y := luma(color7); u := ctx(7).col.u; v := ctx(7).col.v;\n",
 "          y := luma(color7); u := ctx(7).col.u; v := ctx(7).col.v;\n"
 "          -- COLOR UPDATE (rev E): chroma relative to brightness, so shadow\n"
 "          -- skin is not mistaken for grey.\n"
 "          us := (u*128)/largest(y,32); vs := (v*128)/largest(y,32);\n"),
("          weight_neutral := clamp(16-2*magnitude(u)-magnitude(v),0,16);\n",
 "          weight_neutral := clamp(16-2*magnitude(us)-magnitude(vs),0,16);\n"
 "          if us > 4 and vs > 2 then weight_neutral := 0; end if;  -- rev E: warm hues\n"),
("          neutral8 <= (61-y)*weight_neutral;\n",
 "          neutral8 <= ((61-y)*weight_neutral)/2;  -- rev E: half-strength\n"),
("          gp := clamp(16-largest(magnitude(u),magnitude(v)),0,16);\n",
 "          gp := clamp(16-largest(magnitude(us),magnitude(vs)),0,16);\n"),
("          if u > 6 and v > 4 and u < 96 and v < 112 then\n"
 "            sk := clamp(smallest(u-6, v-4), 0, 16);\n",
 "          if us > 6 and vs > 4 and u < 96 and v < 112 then\n"
 "            sk := clamp(smallest(us-6, vs-4), 0, 16);\n"),
]

def main():
    path = RTL / NAME
    if not path.exists():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    text = path.read_text().replace("\r\n", "\n")
    if TAG in text:
        print(f"{NAME}: already rev E, skipped"); return
    for old, new in EDITS:
        if text.count(old) != 1:
            sys.exit(f"{NAME}: anchor not found exactly once (are rev B-D applied?):\n{old}")
        text = text.replace(old, new)
    shutil.copy2(path, path.with_suffix(".vhd.revD"))
    path.write_text(text)
    print(f"{NAME}: updated to rev E")

if __name__ == "__main__":
    main()
