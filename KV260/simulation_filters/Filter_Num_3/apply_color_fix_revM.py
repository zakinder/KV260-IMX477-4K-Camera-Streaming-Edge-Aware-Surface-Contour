# Filter_Num_3 rev M: keep olive / green fabrics (jackets) from being
# neutralised by the gray-world white balance.  Apply after rev L.
# Run from Filter_Num_3 folder:  python apply_color_fix_revM.py
import os, shutil, sys
TAG = "COLOR UPDATE (rev M)"
def patch(path, pairs):
    s = open(path, encoding="utf-8").read()
    if TAG in s:
        print(path, ": rev M already applied"); return
    for old, new in pairs:
        if s.count(old) != 1:
            print("ANCHOR NOT FOUND in", path, ":\n" + old[:90]); sys.exit(1)
        s = s.replace(old, new)
    shutil.copy(path, path + ".revM")
    open(path, "w", encoding="utf-8").write(s)
    print("rev M applied to", path)

# 1) exposure: white balance fades out on clearly coloured green/olive pixels
patch(os.path.join("rtl", "axis_scene_exposure.vhd"), [
 ("    variable wy, g : integer;  -- rev F\n",
  "    variable wy, g : integer;  -- rev F\n"
  "    variable sp, rc, kf : integer;  -- " + TAG + "\n"),
 ("          wy := 48 + clamp(luma(c)-32,0,96)/2;  -- 48..96 (/96)\n",
  "          wy := 48 + clamp(luma(c)-32,0,96)/2;  -- 48..96 (/96)\n"
  "          -- rev M: olive/green objects (G >= R-4, G > B) with clear colour\n"
  "          -- keep their own colour: WB 100% at chroma/luma <= 16/128,\n"
  "          -- falling to 25% at >= 28/128. Greys, walls and skin unchanged.\n"
  "          sp := largest(c(0),largest(c(1),c(2))) - smallest(c(0),smallest(c(1),c(2)));\n"
  "          rc := (sp*128)/largest(luma(c),32);\n"
  "          if c(1) >= c(0)-4 and c(1) > c(2) then\n"
  "            kf := clamp(32-rc,4,16);\n"
  "            wy := (wy*kf)/16;\n"
  "          end if;\n"),
])

# 2) grade: the yellow-cast remover must not grey out olive (green side)
patch(os.path.join("rtl", "axis_designer_grade.vhd"), [
 ("          if magnitude(u7) <= 20 and v7 > 6 then\n",
  "          if magnitude(u7) <= 20 and v7 > 6 and not (u7 < 2 and v7 > 14) then  -- " + TAG + " keep olive\n"),
])
