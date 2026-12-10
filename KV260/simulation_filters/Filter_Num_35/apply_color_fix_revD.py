#!/usr/bin/env python3
"""Apply the rev-D palette / cast correction on top of rev C.

Usage (from KV260/simulation_filters/Filter_Num_3, with rev B and rev C applied):
    python apply_color_fix_revD.py
Keeps an axis_designer_grade.vhd.revC backup. Safe to re-run.

Why: palette samples from the rev-C-era output show darks are neutral
(hair 46,48,50) but mid/high tones keep a yellow cast (G-B = +40..+57 on the
chair, right wall and fleece) and skin is too yellow (G-B ~ R-G). The cast is
luma dependent, so one global white-balance gain cannot remove it.

Fix (designer_grade stage 7, after the rev C grey/skin protection):
  1. Highlight yellow-cast removal: for near-neutral hue (|R-G| <= 20) with a
     yellow lean (G-B > 6), lift B by up to 3/4 of G-B. Strength ramps in with
     luma (0 at Y<=64, full at Y>=128) and fades out for strong yellows
     (G-B 64..96) and as |R-G| approaches 20, so real yellow objects survive.
     A green lean (R<G) also lifts R a little.
  2. Skin hue: for warm colours (R-G > 20) whose G-B exceeds 0.6*(R-G), lift B
     by half the excess, moving orange skin toward a natural skin hue.
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev D)"
NAME = "axis_designer_grade.vhd"

EDITS = [
("    variable sk : integer;  -- COLOR UPDATE (rev C) skin weight 0..16\n",
 "    variable sk : integer;  -- COLOR UPDATE (rev C) skin weight 0..16\n"
 "    variable u7, v7, yb, fv, fu, kk : integer;  -- COLOR UPDATE (rev D)\n"),
("            c7(ch) := color7(ch) + ((y-color7(ch))*(gp*3+sk))/64;\n"
 "          end loop;\n",
 "            c7(ch) := color7(ch) + ((y-color7(ch))*(gp*3+sk))/64;\n"
 "          end loop;\n"
 "          -- COLOR UPDATE (rev D) palette correction on the graded colour.\n"
 "          u7 := c7(0)-c7(1); v7 := c7(1)-c7(2);\n"
 "          yb := clamp(y-64,0,64);\n"
 "          if magnitude(u7) <= 20 and v7 > 6 then\n"
 "            -- highlight / mid-tone yellow cast removal\n"
 "            fv := clamp((96-v7)/2,0,16);\n"
 "            fu := clamp(2*(20-magnitude(u7)),0,16);\n"
 "            kk := (fv*fu)/16;\n"
 "            c7(2) := clamp(c7(2) + (v7*3*yb*kk)/4096,0,255);\n"
 "            if u7 < 0 then\n"
 "              c7(0) := clamp(c7(0) + ((-u7)*yb*kk)/2048,0,255);\n"
 "            end if;\n"
 "          elsif u7 > 20 and v7 > (3*u7)/5 then\n"
 "            -- skin / orange: bring G-B down toward 0.6*(R-G)\n"
 "            c7(2) := clamp(c7(2) + (v7-(3*u7)/5)/2,0,255);\n"
 "          end if;\n"),
]

def main():
    path = RTL / NAME
    if not path.exists():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    text = path.read_text().replace("\r\n", "\n")
    if TAG in text:
        print(f"{NAME}: already rev D, skipped"); return
    for old, new in EDITS:
        if text.count(old) != 1:
            sys.exit(f"{NAME}: anchor not found exactly once (are rev B and rev C applied?):\n{old}")
        text = text.replace(old, new)
    shutil.copy2(path, path.with_suffix(".vhd.revC"))
    path.write_text(text)
    print(f"{NAME}: updated to rev D")

if __name__ == "__main__":
    main()
