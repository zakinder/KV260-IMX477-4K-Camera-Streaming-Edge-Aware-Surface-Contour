library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.live_tone_pkg.all;
use std.env.all;

-- Static test of the pre-render Y, R-G, G-B quantities. Expected entries
-- combine the previous verified tone function with independently calculated
-- signed changes to the regional grade.
entity tb_tone_planes is generic (G_OBSERVE : boolean := false); end entity;
architecture test of tb_tone_planes is
  type triple_t is array(0 to 2) of integer;
  type triple_bank_t is array(natural range <>) of triple_t;
  constant SURFACE : triple_bank_t := ((22,22,24),
    (24,24,26),
    (19,19,20),
    (27,26,27),
    (23,24,25),
    (15,15,16),
    (37,33,30),
    (24,23,21),
    (70,75,55),
    (66,71,51),
    (74,79,59),
    (68,79,57),
    (83,54,37),
    (167,170,151),
    (64,64,64),
    (28,25,30),
    (22,22,22),
    (26,24,23),
    (22,23,26),
    (35,34,33));
  constant BROAD : triple_bank_t := ((22,22,24),
    (22,22,24),
    (21,21,22),
    (22,22,24),
    (21,22,23),
    (15,15,16),
    (36,32,30),
    (19,19,20),
    (70,75,55),
    (70,75,55),
    (70,75,55),
    (70,75,55),
    (80,50,36),
    (165,164,149),
    (64,64,64),
    (20,20,20),
    (22,22,22),
    (24,25,23),
    (24,23,25),
    (35,34,33));
  constant WANT : triple_bank_t := ((21,-36,-20),
    (25,-36,-18),
    (12,-36,-15),
    (34,-35,-17),
    (25,-40,-16),
    (5,-36,-15),
    (61,33,-6),
    (16,-35,-12),
    (127,-16,55),
    (127,-17,54),
    (128,-14,57),
    (127,-15,56),
    (115,149,43),
    (177,3,36),
    (112,-18,-12),
    (37,-7,-16),
    (19,-36,-15),
    (21,-39,-5),
    (26,-33,-20),
    (48,-33,-18));
  function packed(c : triple_t) return rgb888_t is
  begin
    return std_logic_vector(to_unsigned(c(0)*65536+c(1)*256+c(2),24));
  end function;
begin
  process
    variable g : graded_t;
    variable v : triple_t;
  begin
    for i in SURFACE'range loop
      g:=grade(local_tone(packed(SURFACE(i)),packed(BROAD(i)),0));
      v:=(g.luminance,g.red_green,g.green_blue);
      if G_OBSERVE then
        report "P " & integer'image(i) & " " & integer'image(v(0)) & " " &
               integer'image(v(1)) & " " & integer'image(v(2));
      else
        assert v=WANT(i)
          report "Tone case " & integer'image(i) & " got " & integer'image(v(0)) &
                 " " & integer'image(v(1)) & " " & integer'image(v(2)) severity failure;
      end if;
    end loop;
    -- Bright neutral and near-neutral inputs retain their measured chroma.
    g:=grade(local_tone(packed((190,190,190)),packed((190,190,190)),0));
    assert g.red_green=0 and g.green_blue=0 severity failure;
    g:=grade(local_tone(packed((192,190,189)),packed((192,190,189)),0));
    assert g.red_green=2 and g.green_blue=1 severity failure;
    report "TONE PLANE PASS 20 pre-render luminance and chroma triples with signed, neutral and exposure-gated shadow increments";
    finish; wait;
  end process;
end architecture;
