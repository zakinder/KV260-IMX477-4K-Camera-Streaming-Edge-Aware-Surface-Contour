library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.live_tone_pkg.all;
use std.env.all;

entity tb_guarded_tone is end entity;
architecture test of tb_guarded_tone is
  function rgb(r,g,b : integer) return rgb888_t is
  begin return std_logic_vector(to_unsigned(65536*r+256*g+b,24));end;
begin
  process
    procedure compare(s,b,own : rgb888_t; w,y,rg,gb : integer) is
      variable state : local_tone_t;
    begin
      state:=local_tone(s,b,0,std_logic_vector(to_unsigned(w,5)) & own);
      assert state.y=y and state.rg=rg and state.gb=gb
        report "Guarded Y, R-G, G-B got " & integer'image(state.y) & "," & integer'image(state.rg) & "," & integer'image(state.gb) &
               " expected " & integer'image(y) & "," & integer'image(rg) & "," & integer'image(gb) severity failure;
    end;
  begin
    -- Y residual +4, R-G and G-B residuals +4. Directed changes use
    -- independent signs. At Y=40 both trust factors start at 14/16.
    compare(rgb(40,40,40),rgb(48,44,40),rgb(40,40,40),0,44,4,4);
    compare(rgb(40,40,40),rgb(48,44,40),rgb(40,40,40),16,42,1,1);
    compare(rgb(40,40,40),rgb(48,44,40),rgb(44,40,36),16,42,4,4);
    compare(rgb(40,40,40),rgb(48,44,40),rgb(44,44,44),16,44,1,1);
    compare(rgb(40,40,40),rgb(48,44,40),rgb(48,44,40),16,44,4,4);
    -- Y = 58 closes the shadow gate even with the maximum guard.
    compare(rgb(58,58,58),rgb(66,62,58),rgb(58,58,58),16,62,4,4);
    report "GUARDED TONE PASS 6 independently calculated pre-quantization Y and chroma responses";
    finish;wait;
  end process;
end architecture;
