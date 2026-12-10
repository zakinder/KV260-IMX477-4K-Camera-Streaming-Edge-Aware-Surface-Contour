#!/usr/bin/env python3
"""Rev J: cartoon (cel-shaded) look for Filter_Num_3, on top of rev B-I.

Usage (from KV260/simulation_filters/Filter_Num_3):
    python apply_cartoon_revJ.py
Keeps an axis_designer_grade.vhd.revI backup. Safe to re-run.
Set CARTOON := false in axis_designer_grade.vhd to get the rev I baseline back.

Added in axis_designer_grade stage 7, after the colour corrections:
  1. Flat-colour saturation: coloured (non-grey) pixels get chroma x CEL_SAT/16
     (1.25x) around their own luma - cleaner, poster-like colour.
  2. Cel shading: luma snapped toward the centre of CEL_STEP-wide bands
     (32 -> 8 tone levels). CEL_MIX/16 of the snap is applied (13/16), so a
     hint of shading survives inside each band. Hue is preserved because the
     same offset is added to R, G and B.
  3. Ink outlines: where the 5x5 (spacing 8) window sees a strong edge
     (span > INK_EDGE) and the pixel is on the darker side
     (detail < -INK_SIDE), colour is scaled to INK_KEEP/16 (25%) - a dark
     cartoon line that follows real edges only.
Tuning
  thicker / more lines   : lower INK_EDGE (e.g. 28) or INK_SIDE (10)
  thinner / fewer lines  : raise INK_SIDE (20)
  fewer, flatter tones   : CEL_STEP 40 or 48;  CEL_MIX 16 = fully flat
  less colour punch      : CEL_SAT 18 (1.125x)
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev J)"
NAME = "axis_designer_grade.vhd"

EDITS = [
("  constant TONE : tone_curve_t := tone_curve;\n",
 "  constant TONE : tone_curve_t := tone_curve;\n"
 "  -- COLOR UPDATE (rev J) cartoon / cel-shading controls\n"
 "  constant CARTOON  : boolean := true;\n"
 "  constant CEL_STEP : positive := 32;  -- luma band width (8 tones)\n"
 "  constant CEL_MIX  : natural  := 13;  -- /16 strength of band snap\n"
 "  constant CEL_SAT  : natural  := 20;  -- /16 chroma gain on colour\n"
 "  constant INK_EDGE : natural  := 36;  -- edge span threshold\n"
 "  constant INK_SIDE : natural  := 14;  -- darker-side threshold\n"
 "  constant INK_KEEP : natural  := 4;   -- /16 brightness kept on ink\n"),
("    variable us, vs : integer;  -- COLOR UPDATE (rev E) luma-normalised chroma\n",
 "    variable us, vs : integer;  -- COLOR UPDATE (rev E) luma-normalised chroma\n"
 "    variable yc, lq : integer;  -- rev J\n"),
("          c7(2) := clamp(c7(2) - (clamp(96-y,0,96)*10)/96,0,255);\n",
 "          c7(2) := clamp(c7(2) - (clamp(96-y,0,96)*10)/96,0,255);\n"
 "          -- COLOR UPDATE (rev J) cartoon: flat colour, cel bands, ink lines\n"
 "          if CARTOON then\n"
 "            yc := luma(c7);\n"
 "            if gp < 8 then\n"
 "              for ch in 0 to 2 loop\n"
 "                c7(ch) := clamp(yc + ((c7(ch)-yc)*CEL_SAT)/16,0,255);\n"
 "              end loop;\n"
 "              yc := luma(c7);\n"
 "            end if;\n"
 "            lq := clamp((yc/CEL_STEP)*CEL_STEP + CEL_STEP/2,0,255);\n"
 "            for ch in 0 to 2 loop\n"
 "              c7(ch) := clamp(c7(ch) + ((lq-yc)*CEL_MIX)/16,0,255);\n"
 "            end loop;\n"
 "            if ctx(7).span > INK_EDGE and ctx(7).detail < -integer(INK_SIDE) then\n"
 "              for ch in 0 to 2 loop\n"
 "                c7(ch) := (c7(ch)*INK_KEEP)/16;\n"
 "              end loop;\n"
 "            end if;\n"
 "          end if;\n"),
]

def main():
    path = RTL / NAME
    if not path.exists():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    text = path.read_text().replace("\r\n", "\n")
    if TAG in text:
        print(f"{NAME}: already rev J, skipped"); return
    for old, new in EDITS:
        if text.count(old) != 1:
            sys.exit(f"{NAME}: anchor not found exactly once (are rev E-I applied?):\n{old}")
        text = text.replace(old, new)
    shutil.copy2(path, path.with_suffix(".vhd.revI"))
    path.write_text(text)
    print(f"{NAME}: updated to rev J")

if __name__ == "__main__":
    main()
