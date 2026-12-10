#!/usr/bin/env python3
"""Rev H: tone refinement - remove shadow plateaus and contour rings
(on top of rev B-G). Colour settings are not changed.

Usage (from KV260/simulation_filters/Filter_Num_3):
    python apply_color_fix_revH.py
Keeps an axis_designer_grade.vhd.revG backup. Safe to re-run.

Diagnosis (PIC1 rev G result)
  * Colour balanced: hair 55,53,53; wall 207,207,203; skin hue consistent.
  * Luma histogram pile-ups at Y=61 (~89k px) and Y=65 (~53k px), 2-3x their
    neighbours -> flat patches with ring edges on chin, neck, jacket.
  * Sources in axis_designer_grade stage 7/8:
      neutral8 = (61-Y)*weight/2  pulls low-chroma shadows onto Y=61
      band gain clamp(12+u,8,24)  16-level posterise steps, visible in darks
Fix (keeps the stylised look in mid-tones/highlights)
  1. Shadow compression quarter-strength (was half) -> no Y=61 plateau.
  2. Posterise band gain fixed at the minimum (8) for Y < 96, and faded
     linearly up to the normal gain over Y = 96..128, so shadow and
     neck/jacket tones step smoothly without rings.
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev H)"
NAME = "axis_designer_grade.vhd"

EDITS = [
("          neutral8 <= ((61-y)*weight_neutral)/2;  -- rev E: half-strength\n",
 "          -- COLOR UPDATE (rev H): quarter-strength shadow compression\n"
 "          neutral8 <= ((61-y)*weight_neutral)/4;\n"),
("            level8 <= y; color8 <= c7; gain8 <= clamp(12+u,8,24);\n",
 "            -- rev H: minimum band gain in shadows, faded in over Y 96..128\n"
 "            level8 <= y; color8 <= c7;\n"
 "            gain8 <= 8 + ((clamp(12+u,8,24)-8)*clamp(y-96,0,32))/32;\n"),
]

def main():
    path = RTL / NAME
    if not path.exists():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    text = path.read_text().replace("\r\n", "\n")
    if TAG in text:
        print(f"{NAME}: already rev H, skipped"); return
    for old, new in EDITS:
        if text.count(old) != 1:
            sys.exit(f"{NAME}: anchor not found exactly once (are rev C-G applied?):\n{old}")
        text = text.replace(old, new)
    shutil.copy2(path, path.with_suffix(".vhd.revG"))
    path.write_text(text)
    print(f"{NAME}: updated to rev H")

if __name__ == "__main__":
    main()
