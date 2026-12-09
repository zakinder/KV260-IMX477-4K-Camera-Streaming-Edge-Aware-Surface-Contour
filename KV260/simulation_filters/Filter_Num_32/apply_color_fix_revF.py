#!/usr/bin/env python3
"""Rev F: keep shadows warm - luma-weighted white balance (on top of rev C-E).

Usage (from KV260/simulation_filters/Filter_Num_3):
    python apply_color_fix_revF.py
Keeps an axis_scene_exposure.vhd.revE backup. Safe to re-run.

Diagnosis (PIC1 rev E result)
  * Rev E worked on tone: the Y=61 histogram spike fell from 155k to 65k px.
  * Chin (89,82,78) and under-jaw (63,60,63) are still grey; hair (60,59,64)
    is slightly BLUE. Neutrals in highlights are correct (wall 207,207,202).
  * The grey shadows therefore come from the white balance, not the grade:
    the full-strength blue gain (~x1.41) is applied equally to every pixel, so
    dark, weakly-coloured skin is pushed to neutral/blue before any later
    stage can see its hue.
Fix
  * Per-pixel white-balance strength by input luma: 50% at Y<=32 rising
    linearly to 100% at Y>=128. Exposure gain itself is unchanged.
    Highlights / mid-tones keep the rev C correction; shadows keep warmth.
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev F)"
NAME = "axis_scene_exposure.vhd"

EDITS = [
("  signal gain_q8 : gain_vector_t := (others=>UNITY);\n",
 "  signal gain_q8 : gain_vector_t := (others=>UNITY);\n"
 "  -- COLOR UPDATE (rev F): exposure-only gain, used to fade WB in shadows\n"
 "  signal base_q8 : natural range 0 to 1023 := UNITY;\n"),
("            gain_q8 <= wb; frame_lift <= lift;\n",
 "            gain_q8 <= wb; frame_lift <= lift; base_q8 <= base;\n"),
("  scale : process(aclk)\n    variable c : rgb_t;\n",
 "  scale : process(aclk)\n    variable c : rgb_t;\n"
 "    variable wy, g : integer;  -- rev F\n"),
("          for ch in c'range loop products(ch) <= c(ch)*gain_q8(ch); end loop;\n",
 "          -- rev F: WB strength 50% at Y<=32 .. 100% at Y>=128\n"
 "          wy := 48 + clamp(luma(c)-32,0,96)/2;  -- 48..96 (/96)\n"
 "          for ch in c'range loop\n"
 "            g := base_q8 + ((gain_q8(ch)-base_q8)*wy)/96;\n"
 "            products(ch) <= c(ch)*g;\n"
 "          end loop;\n"),
]

def main():
    path = RTL / NAME
    if not path.exists():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    text = path.read_text().replace("\r\n", "\n")
    if TAG in text:
        print(f"{NAME}: already rev F, skipped"); return
    for old, new in EDITS:
        if text.count(old) != 1:
            sys.exit(f"{NAME}: anchor not found exactly once (is rev C applied?):\n{old}")
        text = text.replace(old, new)
    shutil.copy2(path, path.with_suffix(".vhd.revE"))
    path.write_text(text)
    print(f"{NAME}: updated to rev F")

if __name__ == "__main__":
    main()
