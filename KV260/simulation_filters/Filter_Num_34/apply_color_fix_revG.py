#!/usr/bin/env python3
"""Rev G: remove the blue bias in deep shadows (on top of rev D/E/F).

Usage (from KV260/simulation_filters/Filter_Num_3):
    python apply_color_fix_revG.py
Keeps an axis_designer_grade.vhd.revF backup. Safe to re-run.

Diagnosis (PIC1 rev F result)
  * Rev F helped mid shadows: chin 91,81,76 (R-G 10, G-B 6, was 7/3),
    left jaw 103,91,82 (12/8). Highlights still neutral (wall 207,207,203).
  * Deepest shadows still lean blue: under-jaw 59,55,57 (G-B -2),
    hair 55,53,57 (G-B -4).
  * Root cause is in the grade matrix itself: the constant-term weights are
    R -19, G -166, B +787 (Q6), i.e. a fixed +12.3 added to blue and -2.6 to
    green on EVERY pixel. Brighter pixels hide it; in deep shadow it becomes
    a visible blue cast that no white balance upstream can cancel.
Fix
  * After the rev D palette step, subtract a shadow-only blue offset:
    10 at Y = 0 fading linearly to 0 at Y = 96. Mid-tones and highlights are
    unchanged, so the tuned look of the grade is preserved there.
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev G)"
NAME = "axis_designer_grade.vhd"

EDITS = [
("            c7(2) := clamp(c7(2) + (v7-(3*u7)/5)/2,0,255);\n"
 "          end if;\n",
 "            c7(2) := clamp(c7(2) + (v7-(3*u7)/5)/2,0,255);\n"
 "          end if;\n"
 "          -- COLOR UPDATE (rev G): cancel the grade matrix's constant blue\n"
 "          -- bias (+12/64ths of B) in deep shadows: -10 at Y=0 .. 0 at Y>=96.\n"
 "          c7(2) := clamp(c7(2) - (clamp(96-y,0,96)*10)/96,0,255);\n"),
]

def main():
    path = RTL / NAME
    if not path.exists():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    text = path.read_text().replace("\r\n", "\n")
    if TAG in text:
        print(f"{NAME}: already rev G, skipped"); return
    for old, new in EDITS:
        if text.count(old) != 1:
            sys.exit(f"{NAME}: anchor not found exactly once (is rev D applied?):\n{old}")
        text = text.replace(old, new)
    shutil.copy2(path, path.with_suffix(".vhd.revF"))
    path.write_text(text)
    print(f"{NAME}: updated to rev G")

if __name__ == "__main__":
    main()
