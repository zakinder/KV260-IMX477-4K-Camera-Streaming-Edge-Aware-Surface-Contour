# Filter_Num_3 rev N: olive / green-yellow fabric keeps its hue through the
# grade matrix (which pushes it to brown).  Apply after rev M.
# Run from Filter_Num_3 folder:  python apply_color_fix_revN.py
import os, shutil, sys
P = os.path.join("rtl", "axis_designer_grade.vhd")
TAG = "COLOR UPDATE (rev N)"
s = open(P, encoding="utf-8").read()
if TAG in s:
    print("rev N already applied"); sys.exit(0)
def rep(old, new):
    global s
    if s.count(old) != 1:
        print("ANCHOR NOT FOUND (apply rev L/M first):\n" + old[:90]); sys.exit(1)
    s = s.replace(old, new)

rep("    variable wk, yw : integer;  -- COLOR UPDATE (rev L)\n",
    "    variable wk, yw : integer;  -- COLOR UPDATE (rev L)\n"
    "    variable gq, om : integer;  -- " + TAG + "\n")
rep("          -- rev L: input is warm (R>G>B) but dark -> restore chroma, fading\n",
"""          -- rev N: olive input (R ~ G, G clearly above B, not bright) -> put
          -- the input's own hue back (75%) at the graded brightness, with
          -- 5/4 chroma. Walls/greys (low relative chroma) are not touched.
          if u >= -8 and u <= 6 and v >= 8 and vs >= 14 and y < 170 then
            yw := luma(c7);
            gq := yw - (77*u - 29*((5*v)/4))/256;
            om := 12;  -- /16 strength
            c7(0) := clamp(c7(0) + ((gq+u-c7(0))*om)/16,0,255);
            c7(1) := clamp(c7(1) + ((gq-c7(1))*om)/16,0,255);
            c7(2) := clamp(c7(2) + ((gq-(5*v)/4-c7(2))*om)/16,0,255);
          end if;
          -- rev L: input is warm (R>G>B) but dark -> restore chroma, fading
""")
shutil.copy(P, P + ".revN")
open(P, "w", encoding="utf-8").write(s)
print("rev N applied to", P)
