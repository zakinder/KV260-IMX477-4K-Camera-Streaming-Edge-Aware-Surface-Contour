#!/usr/bin/env python3
"""Rev I: baseline hardening from PIC2-PIC5 review (on top of rev B-H).

Usage (from KV260/simulation_filters/Filter_Num_3):
    python apply_color_fix_revI.py
Keeps an axis_designer_grade.vhd.revH backup. Safe to re-run.

Findings (PIC2-PIC5, rev H)
  * Colour balance holds on every scene: neutral pixels average R-G 0.7..2.5,
    G-B 3.0..4.6 - within the +-5 target.
  * PIC3 has 9.2% of pixels at 255 - mostly the genuinely blown window;
    left unchanged (a highlight knee would dim every white).
  * PIC4 / PIC5: visible contour rings on the smooth grey wall gradients
    (histogram plateaus 8-17x neighbours at Y 181-195). Rev H only softened
    the posterise step below Y=96; flat neutral gradients above that still
    get full 16-level banding.
Fix
  * axis_designer_grade: flat, near-neutral areas (grey weight gp >= 8 and
     local span < 12) use the minimum band gain, so walls and sky-like
     gradients stay smooth. Textured / coloured regions keep the stylised
     posterise look.
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev I)"

EDITS = {
"axis_designer_grade.vhd": [
("            gain8 <= 8 + ((clamp(12+u,8,24)-8)*clamp(y-96,0,32))/32;\n",
 "            -- COLOR UPDATE (rev I): flat near-neutral gradients stay smooth\n"
 "            if gp >= 8 and ctx(7).span < 12 then\n"
 "              gain8 <= 8;\n"
 "            else\n"
 "              gain8 <= 8 + ((clamp(12+u,8,24)-8)*clamp(y-96,0,32))/32;\n"
 "            end if;\n"),
],
}

def main():
    if not RTL.is_dir():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    for name, edits in EDITS.items():
        path = RTL / name
        text = path.read_text().replace("\r\n", "\n")
        if TAG in text:
            print(f"{name}: already rev I, skipped"); continue
        for old, new in edits:
            if text.count(old) != 1:
                sys.exit(f"{name}: anchor not found exactly once (is rev H applied?):\n{old}")
            text = text.replace(old, new)
        shutil.copy2(path, path.with_suffix(".vhd.revH"))
        path.write_text(text)
        print(f"{name}: updated to rev I")

if __name__ == "__main__":
    main()
