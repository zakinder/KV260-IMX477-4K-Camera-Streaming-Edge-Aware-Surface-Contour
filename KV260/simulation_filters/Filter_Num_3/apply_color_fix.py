#!/usr/bin/env python3
"""Apply the rev-B colour fixes to Filter_Num_3/rtl.

Usage (from KV260/simulation_filters/Filter_Num_3):
    python apply_color_fix.py            # edits rtl/ in place, keeps *.orig backups
Copy the new axis_scene_exposure.vhd into rtl/ as well (this script does it if
the file sits next to the script).
"""
import pathlib, shutil, sys

HERE = pathlib.Path(__file__).resolve().parent
RTL = pathlib.Path.cwd() / "rtl"

EDITS = {
"axis_tone_contour.vhd": [
("  constant CURVE : curve_t := build_curve;\n",
"""  constant CURVE : curve_t := build_curve;
  -- COLOR UPDATE (rev B): saturation-aware vibrance instead of a flat 1.5x.
  -- Near-neutral pixels (span < 6) get no boost, so a residual cast is not
  -- amplified into a visible tint; mid saturation gets the full G_CHROMA_Q8;
  -- already-saturated colour rolls off to 1/4 of the boost.
  type vib_t is array (0 to 255) of integer range 0 to 128;
  function build_vibrance return vib_t is
    variable t : vib_t;
    variable e : integer;
  begin
    e := G_CHROMA_Q8 - 256;
    for s in t'range loop
      if s < 6 then t(s) := 0;
      elsif s < 30 then t(s) := (e*(s-6)+12)/24;
      elsif s <= 96 then t(s) := e;
      else t(s) := work.pic2_types.largest(e/4, e - (3*e*(s-96)+256)/512);
      end if;
    end loop;
    return t;
  end function;
  constant VIBRANCE : vib_t := build_vibrance;
"""),
("        gain_delay <= 256 + clamp_int(255 - v_span, 0, G_CHROMA_Q8 - 256);\n",
"""        -- Skin / orange hue sector (R >= G >= B, R > B) receives half the boost.
        if center_part.r > center_part.b and center_part.r >= center_part.g and center_part.g >= center_part.b then
          gain_delay <= 256 + VIBRANCE(v_span) / 2;
        else
          gain_delay <= 256 + VIBRANCE(v_span);
        end if;
"""),
],
"axis_designer_grade.vhd": [
("    variable u, v, weight_neutral, shift, delta : integer;\n",
"""    variable u, v, weight_neutral, shift, delta : integer;
    variable gp : integer;
    variable c7 : rgb_t;
"""),
("          level8 <= y; color8 <= color7; gain8 <= clamp(14+3*u,8,52);\n",
"""          -- COLOR UPDATE (rev B) gray protection: when the white-balanced
          -- input is near neutral, pull the graded colour 75% of the way to
          -- its own luma so the 21-term grade matrix cannot tint greys/whites.
          gp := clamp(16-2*largest(magnitude(u),magnitude(v)),0,16);
          for ch in 0 to 2 loop
            c7(ch) := color7(ch) + ((y-color7(ch))*gp*3)/64;
          end loop;
          -- Band (posterise) gain was 14+3u (up to 52): it grew with R-G and
          -- blotched skin. Capped at 24 for smoother faces.
          level8 <= y; color8 <= c7; gain8 <= clamp(12+u,8,24);
"""),
],
}

def main():
    if not RTL.is_dir():
        sys.exit("Run this from the Filter_Num_3 folder (rtl/ not found).")
    for name, edits in EDITS.items():
        path = RTL / name
        text = path.read_text().replace("\r\n", "\n")
        if "COLOR UPDATE (rev B)" in text:
            print(f"{name}: already updated, skipped"); continue
        for old, new in edits:
            if text.count(old) != 1:
                sys.exit(f"{name}: anchor not found exactly once:\n{old}")
            text = text.replace(old, new)
        shutil.copy2(path, path.with_suffix(".vhd.orig"))
        path.write_text(text)
        print(f"{name}: updated")
    src = HERE / "axis_scene_exposure.vhd"
    dst = RTL / src.name
    if src.exists() and "COLOR UPDATE (rev B)" in dst.read_text():
        print("axis_scene_exposure.vhd: already updated, skipped")
    elif src.exists():
        shutil.copy2(RTL / src.name, RTL / (src.name + ".orig"))
        shutil.copy2(src, RTL / src.name)
        print("axis_scene_exposure.vhd: replaced")

if __name__ == "__main__":
    main()
