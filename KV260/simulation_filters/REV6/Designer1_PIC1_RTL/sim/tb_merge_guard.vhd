library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.live_tone_pkg.all;
use std.env.all;

-- The fixtures drive the pre-tone register through 3 real vote blocks.
-- Neighbors in a uniform field have the same residual label at both scales.
entity tb_merge_guard is end entity;
architecture test of tb_merge_guard is
  constant W : positive := 128;
  constant H : positive := 128;
  type ints is array(natural range <>) of integer;
  type wires is array(natural range <>) of std_logic_vector(28 downto 0);
  type triple is array(0 to 2) of integer;
  type triples is array(natural range <>) of triple;
  constant TR : ints := (6,8,6);
  constant TC : ints := (18,18,24);
  constant DIFF : ints := (0,2,3,4,5,17,18,3,3,4,-3,1,0,3,0,-18);
  constant RIDGE : ints := (0,0,0,0,0,0,0,140,144,0,0,32,32,0,0,0);
  constant EXPECTED : triples := ((0,0,0),(0,0,0),(4,0,4),(12,4,12),(16,12,16),
    (16,16,16),(0,0,16),(16,16,16),(0,0,16),(0,0,0),(4,0,4),(6,4,6),(0,0,0),
    (4,0,4),(0,0,0),(0,0,16));
  function rgb(r,g,b : integer) return integer is
  begin return r*65536+g*256+b; end;
  function gray(v : integer) return integer is
  begin return rgb(v,v,v); end;
  function idx(i : integer) return integer is
  begin return (i mod W)/32+4*((i/W) /32);end;
  function source(i : integer) return integer is
    variable dx : integer:=abs((i mod W) mod 32-16);
    variable dy : integer:=abs((i/W) mod 32-16);
  begin
    if idx(i)=9 and (dx>=7 or dy>=7) then return gray(30); end if;
    if idx(i)=13 and (dx>0 or dy>0) then return gray(42); end if;
    return gray(40);
  end;
  function broad(i : integer) return integer is
    variable v : integer;
  begin
    if idx(i)=14 then v:=rgb(43,40,37); else v:=gray(40-DIFF(idx(i))); end if;
    if i=0 then v:=v+2**25; end if;
    if i mod W=W-1 then v:=v+2**24; end if;
    return v;
  end;
  signal clk,rst_n,vi,ro : std_logic := '0';
  signal ris,vos : std_logic_vector(0 to 2);
  signal gs : wires(0 to 2);
  signal b : natural range 0 to 2**26-1 := 0;
  signal s : natural range 0 to 2**24-1 := 0;
  signal e : natural range 0 to 2**28-1 := 0;
begin
  clk<=not clk after 5 ns;
  banks : for k in 0 to 2 generate
    dut : entity work.portrait_structure_vote generic map(W,H,TR(k),TC(k))
      port map(clk,rst_n,b,s,e,vi,ris(k),open,open,open,open,vos(k),ro,open,gs(k));
  end generate;
  process
    variable sent,got,cycles,p,centers,same : natural := 0;
    variable held : boolean := false;
    variable old : wires(0 to 2);
  begin
    for j in 1 to 4 loop wait until rising_edge(clk);end loop;
    rst_n<='1';ro<='1';
    while got<W*H loop
      wait until rising_edge(clk);cycles:=cycles+1;
      assert cycles<8*W*H severity failure;
      assert ris=(ris'range=>ris(0)) and vos=(vos'range=>vos(0)) report "Changed threshold displaced stream" severity failure;
      if vi='1' and ris(0)='1' then sent:=sent+1; end if;
      if held then assert vos="111" and gs=old report "Merge guard changed under stall" severity failure; end if;
      held:=vos(0)='1' and ro='0';old:=gs;
      if vos(0)='1' and ro='1' then
        if (got mod W) mod 32=16 and (got/W) mod 32=16 then
          p:=idx(got);centers:=centers+1;
          if p=13 then same:=gray(42);else same:=gray(40);end if;
          for k in 0 to 2 loop
            assert to_integer(unsigned(gs(k)(28 downto 24)))=EXPECTED(p)(k)
              report "Guard at field " & integer'image(p) & " lane " & integer'image(k) &
                     " measured " & integer'image(to_integer(unsigned(gs(k)(28 downto 24)))) severity failure;
            if p/=9 then assert to_integer(unsigned(gs(k)(23 downto 0)))=same report "Incorrect same-side center" severity failure;end if;
          end loop;
        end if;
        got:=got+1;
      end if;
      if vi='0' or ris(0)='1' then
        vi<='0';
        if sent<W*H and cycles mod 31>=4 then
          b<=broad(sent);s<=source(sent);e<=RIDGE(idx(sent));vi<='1';
        end if;
      end if;
      if cycles mod 53<13 then ro<='0';else ro<='1';end if;
    end loop;
    assert centers=16 and sent=W*H severity failure;
    report "MERGE GUARD PASS 48 pre-tone support/threshold results across TR 6/8 and TC 18/24 with stalled transfers";
    finish;wait;
  end process;
end architecture;
