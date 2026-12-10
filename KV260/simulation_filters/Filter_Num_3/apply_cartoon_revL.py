# Filter_Num_3 rev L: warm shadow skin (eye sockets), easier eye-white lift,
# stronger flat cartoon areas.  Apply after rev K.
# Run from Filter_Num_3 folder:  python apply_cartoon_revL.py
import os, shutil, sys
P = os.path.join("rtl", "axis_designer_grade.vhd")
TAG = "COLOR UPDATE (rev L)"
s = open(P, encoding="utf-8").read()
if TAG in s:
    print("rev L already applied"); sys.exit(0)

def rep(old, new):
    global s
    if s.count(old) != 1:
        print("ANCHOR NOT FOUND (apply rev K first):\n" + old[:90]); sys.exit(1)
    s = s.replace(old, new)

# 3) stronger flat areas
rep("  constant CEL_MIX  : natural  := 13;  -- /16 strength of band snap\n", "  constant CEL_MIX  : natural  := 16;  -- /16 band snap (rev L, was 13)\n")
# controls
rep("  constant EYE_LIFT : natural  := 10;  -- /16 lift of small bright neutral spots\n",
    "  constant EYE_LIFT : natural  := 10;  -- /16 lift of small bright neutral spots\n"
    "  -- " + TAG + " shadow-skin warmth\n"
    "  constant WARM_GAIN : natural := 24;  -- /16 chroma gain on dark warm skin\n"
    "  constant WARM_TOP  : natural := 120; -- luma where the boost has faded out\n")
rep("    variable fq, eye : integer;  -- COLOR UPDATE (rev K)\n",
    "    variable fq, eye : integer;  -- COLOR UPDATE (rev K)\n    variable wk, yw : integer;  -- " + TAG + "\n")

# 1) dark warm skin keeps its colour (eye sockets stayed flat grey)
rep("          -- COLOR UPDATE (rev J) cartoon: flat colour, cel bands, ink lines",
"""          -- rev L: input is warm (R>G>B) but dark -> restore chroma, fading
          -- out from Y=60 to WARM_TOP so lit skin is unchanged.
          if u > 1 and v > 0 and y < WARM_TOP and gp >= 2 then
            yw := luma(c7);
            wk := 16 + ((WARM_GAIN-16)*clamp(WARM_TOP-y,0,60))/60;
            for ch in 0 to 2 loop
              c7(ch) := clamp(yw + ((c7(ch)-yw)*wk)/16 + ((ch-1)*(-1)*clamp(WARM_TOP-y,0,60))/30,0,255);
            end loop;
          end if;
          -- COLOR UPDATE (rev J) cartoon: flat colour, cel bands, ink lines""")

# 2) easier eye-white / catch-light detection (dim whites inside shadow)
rep("if ctx(7).light > 4 and ctx(7).detail > 6 and gp >= 4 and yc > 60 then",
    "if ctx(7).light > 2 and ctx(7).detail > 3 and gp >= 2 and yc > 40 then  -- rev L (was 4/6/4/60)")

shutil.copy(P, P + ".revL")
open(P, "w", encoding="utf-8").write(s)
print("rev L applied to", P)
