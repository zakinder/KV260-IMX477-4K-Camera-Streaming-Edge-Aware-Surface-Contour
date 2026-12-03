library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

-- Drive the actual contour reconstruction with a vertical color step.
-- The guide is fixed at the value of identical neutral source and context
-- RGB (50,50,50), so no camera-derived exposure lift is present.
entity tb_contour_threshold is end entity;
architecture test of tb_contour_threshold is
  constant W : positive := 72;
  constant H : positive := 32;
  type triplet_t is array(0 to 2) of natural range 0 to 255;
  type bank_t is array(0 to 7) of triplet_t;
  constant RIGHT_RGB : bank_t := ((50,50,50),(52,52,52),(56,56,56),(62,62,62),
                                   (65,65,65),(66,66,66),(82,82,82),(60,45,50));
  constant N : natural := W*H*RIGHT_RGB'length;
  function packed(i : natural) return natural is
    variable rel : natural := i mod (W*H);
    variable v : triplet_t := (50,50,50);
    variable word : natural;
  begin
    if rel mod W>=W/2 then v:=RIGHT_RGB(i/(W*H)); end if;
    word:=65536*v(0)+256*v(1)+v(2);
    if rel=0 then word:=word+2**25; end if;
    if rel mod W=W-1 then word:=word+2**24; end if;
    return word;
  end function;
  signal clk,rst_n,vi,ri,vo,ro : std_logic := '0';
  signal si,so : natural range 0 to 2**26-1 := 0;
begin
  clk<=not clk after 5 ns;
  dut : entity work.portrait_stroke_axis generic map(W,H)
       port map(clk,rst_n,si,13+1024*24,vi,ri,so,vo,ro);
  process
    variable sent, got, cyc, p, x, changed, near_boundary : natural := 0;
    variable stalled : boolean := false;
    variable last_word, expected : natural := 0;
  begin
    for i in 1 to 4 loop wait until rising_edge(clk); end loop;
    rst_n<='1'; ro<='1';
    while got<N loop
      wait until rising_edge(clk); cyc:=cyc+1;
      assert cyc<N*6 report "Contour threshold timeout" severity failure;
      if vi='1' and ri='1' then sent:=sent+1; end if;
      if stalled then assert vo='1' and so=last_word report "Stalled output changed" severity failure; end if;
      stalled:=vo='1' and ro='0'; last_word:=so;
      if vo='1' and ro='1' then
        p:=got/(W*H); x:=got mod W; expected:=packed(got);
        assert so/2**24=expected/2**24 report "Framing mismatch" severity failure;
        if p<=4 or p=7 then
          -- The 15-code step has at most 15 seed codes; the tangent track
          -- adds at most two. The continuation test requires 18. The last
          -- step has constant weighted luma, hence zero gradient and seed.
          assert so=expected report "Unexpected ink on step " & integer'image(p) severity failure;
        else
          if so/=expected then
            assert x>=W/2-6 and x<=W/2+2 report "Ink escaped boundary" severity failure;
            assert (so/65536 mod 256)<=(expected/65536 mod 256) and
                   (so/256 mod 256)<=(expected/256 mod 256) and
                   so mod 256<=expected mod 256 report "Ink increased a channel" severity failure;
            changed:=changed+1;
            if x=W/2-2 then near_boundary:=near_boundary+1; end if;
          end if;
        end if;
        if got mod (W*H)=W*H-1 then
          if p=5 or p=6 then
            assert changed>=H and near_boundary=H report "Missing sustained dark contour" severity failure;
          end if;
          changed:=0; near_boundary:=0;
        end if;
        got:=got+1;
      end if;
      if vi='0' or ri='1' then
        vi<='0';
        if sent<N and cyc mod 23>=4 then si<=packed(sent); vi<='1'; end if;
      end if;
      if cyc mod 41<8 then ro<='0'; else ro<='1'; end if;
    end loop;
    assert sent=N severity failure;
    report "CONTOUR THRESHOLD PASS 8 consecutive live step frames; 0,2,6,12,15 and equal-luma chroma steps pass intact; 16 and 32 produce a confined dark contour";
    finish;wait;
  end process;
end architecture;
