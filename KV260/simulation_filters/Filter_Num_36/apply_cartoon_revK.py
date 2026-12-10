# Filter_Num_3 rev K: smooth cel bands, hue-preserving shading,
# no muddy yellows, eye-white / catch-light lift.
# Run from Filter_Num_3 folder:  python apply_cartoon_revK.py
import os, shutil, sys
P = os.path.join("rtl", "axis_designer_grade.vhd")
TAG = "COLOR UPDATE (rev K)"
s = open(P, encoding="utf-8").read()
if TAG in s:
    print("rev K already applied"); sys.exit(0)

def rep(old, new):
    global s
    if s.count(old) != 1:
        print("ANCHOR NOT FOUND (apply rev J first):\n" + old[:80]); sys.exit(1)
    s = s.replace(old, new)

# 1) new controls
rep("  constant INK_KEEP : natural  := 4;   -- /16 brightness kept on ink\n",
    "  constant INK_KEEP : natural  := 4;   -- /16 brightness kept on ink\n"
    "  -- " + TAG + " soft cel bands + eye-white lift\n"
    "  constant CEL_SOFT : boolean  := true; -- ramped band edges (no hard steps)\n"
    "  constant EYE_LIFT : natural  := 10;  -- /16 lift of small bright neutral spots\n")

# 2) variables
rep("    variable yc, lq : integer;  -- rev J\n",
    "    variable yc, lq : integer;  -- rev J\n"
    "    variable fq, eye : integer;  -- " + TAG + "\n")

# 3) orange/skin rule must not touch pure yellows (was making them olive)
rep("          elsif u7 > 20 and v7 > (3*u7)/5 then",
    "          elsif u7 > 20 and v7 > (3*u7)/5 and v7 < 2*u7 and c7(2) > 24 then  -- rev K: skin only")

# 4) replace hard band snap with soft, hue-preserving snap + eye-white lift
rep("""            lq := clamp((yc/CEL_STEP)*CEL_STEP + CEL_STEP/2,0,255);
            for ch in 0 to 2 loop
              c7(ch) := clamp(c7(ch) + ((lq-yc)*CEL_MIX)/16,0,255);
            end loop;""",
"""            -- rev K: soft staircase. Inside each 32-level band the tone is
            -- flattened (slope 0.4) but the band edges ramp (slope 2) so
            -- gradients no longer jump between tones.
            fq := yc mod CEL_STEP;
            if not CEL_SOFT then
              lq := (yc/CEL_STEP)*CEL_STEP + CEL_STEP/2;
            elsif fq < 6 then
              lq := (yc/CEL_STEP)*CEL_STEP + 2*fq;
            elsif fq < 26 then
              lq := (yc/CEL_STEP)*CEL_STEP + 12 + ((fq-6)*2)/5;
            else
              lq := (yc/CEL_STEP)*CEL_STEP + 20 + 2*(fq-26);
            end if;
            lq := clamp(lq,0,255);
            -- rev K: eye whites / catch-lights: small spot brighter than its
            -- ring, near neutral -> keep it out of the band and lift it.
            eye := 0;
            if ctx(7).light > 4 and ctx(7).detail > 6 and gp >= 4 and yc > 60 then
              eye := clamp(ctx(7).detail,0,48);
              lq := yc;
            end if;
            -- hue-preserving: scale RGB by lq/yc instead of adding a constant
            for ch in 0 to 2 loop
              c7(ch) := clamp(c7(ch) + (c7(ch)*(lq-yc)*CEL_MIX)/(16*largest(yc,16)),0,255);
            end loop;
            if eye > 0 then
              for ch in 0 to 2 loop
                c7(ch) := clamp(c7(ch) + (yc-c7(ch))/2 + (eye*EYE_LIFT)/16,0,255);
              end loop;
            end if;""")

# 5) ink must not land on the bright side (eye whites)
rep("            if ctx(7).span > INK_EDGE and ctx(7).detail < -integer(INK_SIDE) then",
    "            if eye = 0 and ctx(7).span > INK_EDGE and ctx(7).detail < -integer(INK_SIDE) then")

shutil.copy(P, P + ".revK")  # backup (file before rev K)
open(P, "w", encoding="utf-8").write(s)
print("rev K applied to", P)
