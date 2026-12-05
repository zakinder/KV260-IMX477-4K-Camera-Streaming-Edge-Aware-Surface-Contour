#!/usr/bin/env python3
"""Apply the rev-C colour tuning on top of rev B in Filter_Num_3/rtl.

Usage (from KV260/simulation_filters/Filter_Num_3, with rev B already applied):
    python apply_color_fix_revC.py
Keeps *.revB backups of every file it changes. Safe to re-run (skips files
already marked "COLOR UPDATE (rev C)").

Changes
  axis_scene_exposure.vhd  white balance at full strength, range 0.70..1.60
  axis_tone_contour.vhd    skin/orange sector gets 1/4 of the vibrance boost (was 1/2)
  axis_designer_grade.vhd  neutral point moved to true grey (G-B = 0),
                           wider grey protection (|u|,|v| up to 16),
                           skin protection: 25% pull to luma + smoothest banding
"""
import pathlib, shutil, sys

RTL = pathlib.Path.cwd() / "rtl"
TAG = "COLOR UPDATE (rev C)"

EDITS = {
"axis_scene_exposure.vhd": [
("  constant WB_MIN        : natural := 205;  -- 0.80\n",
 "  -- COLOR UPDATE (rev C): wider white-balance range, full-strength correction.\n"
 "  constant WB_MIN        : natural := 179;  -- 0.70\n"),
("  constant WB_MAX        : natural := 358;  -- 1.40\n",
 "  constant WB_MAX        : natural := 410;  -- 1.60\n"),
("            -- 3/4-strength gray-world correction, clamped to 0.80 .. 1.40\n"
 "            wb(0) := clamp(UNITY+(3*(ratio(0)-UNITY))/4, WB_MIN, WB_MAX);\n"
 "            wb(1) := UNITY;\n"
 "            wb(2) := clamp(UNITY+(3*(ratio(1)-UNITY))/4, WB_MIN, WB_MAX);\n",
 "            -- Full-strength gray-world correction, clamped to 0.70 .. 1.60\n"
 "            wb(0) := clamp(ratio(0), WB_MIN, WB_MAX);\n"
 "            wb(1) := UNITY;\n"
 "            wb(2) := clamp(ratio(1), WB_MIN, WB_MAX);\n"),
],
"axis_tone_contour.vhd": [
("        -- Skin / orange hue sector (R >= G >= B, R > B) receives half the boost.\n",
 "        -- COLOR UPDATE (rev C): skin / orange hue sector (R >= G >= B, R > B)\n"
 "        -- receives a quarter of the boost (rev B: half) so faces stay natural.\n"),
("          gain_delay <= 256 + VIBRANCE(v_span) / 2;\n",
 "          gain_delay <= 256 + VIBRANCE(v_span) / 4;\n"),
],
"axis_designer_grade.vhd": [
("    variable gp : integer;\n",
 "    variable gp : integer;\n"
 "    variable sk : integer;  -- COLOR UPDATE (rev C) skin weight 0..16\n"),
("          weight_neutral := clamp(16-2*magnitude(u)-magnitude(v-6),0,16);\n",
 "          -- COLOR UPDATE (rev C): neutral centred on true grey (was G-B = 6).\n"
 "          weight_neutral := clamp(16-2*magnitude(u)-magnitude(v),0,16);\n"),
("          gp := clamp(16-2*largest(magnitude(u),magnitude(v)),0,16);\n"
 "          for ch in 0 to 2 loop\n"
 "            c7(ch) := color7(ch) + ((y-color7(ch))*gp*3)/64;\n"
 "          end loop;\n",
 "          -- rev C: protection now fades out at |u|,|v| = 16 (rev B: 8) so\n"
 "          -- beige / light-grey fabric and walls stay neutral.\n"
 "          gp := clamp(16-largest(magnitude(u),magnitude(v)),0,16);\n"
 "          -- rev C skin protection: R > G > B with R-G and G-B both moderate.\n"
 "          -- Pull 25% toward luma to stop the grade matrix turning skin orange.\n"
 "          if u > 6 and v > 4 and u < 96 and v < 112 then\n"
 "            sk := clamp(smallest(u-6, v-4), 0, 16);\n"
 "          else\n"
 "            sk := 0;\n"
 "          end if;\n"
 "          for ch in 0 to 2 loop\n"
 "            c7(ch) := color7(ch) + ((y-color7(ch))*(gp*3+sk))/64;\n"
 "          end loop;\n"),
("          level8 <= y; color8 <= c7; gain8 <= clamp(12+u,8,24);\n",
 "          -- rev C: skin gets the smoothest band gain (8) to remove blotches.\n"
 "          if sk >= 8 then\n"
 "            level8 <= y; color8 <= c7; gain8 <= 8;\n"
 "          else\n"
 "            level8 <= y; color8 <= c7; gain8 <= clamp(12+u,8,24);\n"
 "          end if;\n"),
],
}

def main():
    if not RTL.is_dir():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    for name, edits in EDITS.items():
        path = RTL / name
        text = path.read_text().replace("\r\n", "\n")
        if TAG in text:
            print(f"{name}: already rev C, skipped"); continue
        for old, new in edits:
            if text.count(old) != 1:
                sys.exit(f"{name}: anchor not found exactly once (is rev B applied?):\n{old}")
            text = text.replace(old, new)
        shutil.copy2(path, path.with_suffix(".vhd.revB"))
        path.write_text(text)
        print(f"{name}: updated to rev C")

if __name__ == "__main__":
    main()
