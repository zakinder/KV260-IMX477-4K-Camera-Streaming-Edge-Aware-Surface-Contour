library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

-- A sample in each tile carries a distinct edge amplitude and support pattern.
-- Context and original source-guide alignment are checked at every address.
entity tb_region_threshold is end entity;
architecture test of tb_region_threshold is
  constant W : positive := 128;
  constant H : positive := 128;
  constant N : natural := W*H;
  type bank_t is array(0 to 15) of natural;
  type rgb3_t is array(0 to 2) of integer;
  constant STEP : bank_t := (0,2,3,4,5,6,8,8,12,12,12,12,12,12,12,12);
  constant WANT_SURFACE : bank_t := (3947580,3947580,3947580,3947580,3947580,3947580,3947580,3947580,3947580,4473924,3947580,3947580,4342338,3947580,3947580,3947580);
  constant WANT_CONTEXT : bank_t := (3947580,4013373,4013373,4079166,4013373,4013373,4079166,3881787,4342338,4342338,4342338,4210752,4342338,4143932,5066061,4802889);
  type sample_t is record
    s,b : natural range 0 to 2**24-1;
    ev : natural range 0 to 255;
  end record;
  function pack(rgb : rgb3_t) return natural is
  begin return 65536*rgb(0)+256*rgb(1)+rgb(2); end function;
  function sample(x,y : natural) return sample_t is
    variable p : natural := 4*(y/32)+x/32;
    variable dx : integer := integer(x mod 32)-16;
    variable dy : integer := integer(y mod 32)-16;
    variable a : rgb3_t := (60,60,60);
    variable s,b : rgb3_t;
    variable d : integer := STEP(p);
    variable ev : natural := 0;
    variable cross : boolean := dx<0;
  begin
    if p=6 then cross:=dy>0; end if;
    if p=7 then d:=-d; end if;
    if p=8 then ev:=144; end if;
    if p=9 then cross:=dx/=0 or dy/=0; end if;
    if p=10 then cross:=(dx<0 and dy=0); end if;
    if p=11 then cross:=(dx<0 and dy/=0); end if;
    if p=12 then cross:=dx/=0; end if;
    s:=a;
    if p=13 then
      -- Opponent-only difference with the same weighted luminance.
      if cross then s:=(a(0)+d,a(1)-d/2,a(2)); end if;
      b:=(a(0)+d/2,a(1)-d/4,a(2));
    else
      for k in a'range loop
        if cross then s(k):=a(k)+d; end if;
        b(k):=a(k)+d/2;
      end loop;
    end if;
    if p=14 then b:=(78,78,78); end if;
    if p=15 then b:=(77,77,77); end if;
    return (pack(s),pack(b),ev);
  end function;
  function framed(i, color : natural) return natural is
    variable v : natural := color;
  begin
    if i=0 then v:=v+2**25; end if;
    if i mod W=W-1 then v:=v+2**24; end if;
    return v;
  end function;
  signal clk,rst_n,vi,ri,vo,ro : std_logic := '0';
  signal wi,wo : natural range 0 to 2**26-1 := 0;
  signal si,so,ctx : natural range 0 to 2**24-1 := 0;
  signal ei,eo,g : natural range 0 to 2**28-1 := 0;
begin
  clk<=not clk after 5 ns;
  dut : entity work.portrait_structure_vote generic map(W,H)
    port map(clk,rst_n,wi,si,ei,vi,ri,wo,so,eo,g,vo,ro,ctx);
  process
    variable sent,got,cyc,p,checks : natural := 0;
    variable s : sample_t;
    variable held : boolean := false;
    variable ws,cs,ss,gs : natural;
  begin
    for k in 1 to 3 loop wait until rising_edge(clk); end loop;
    rst_n<='1';
    while got<N loop
      wait until rising_edge(clk);cyc:=cyc+1;
      assert cyc<8*N report "Region threshold timeout" severity failure;
      if vi='1' and ri='1' then sent:=sent+1; end if;
      if held then
        assert vo='1' and wo=ws and ctx=cs and so=ss and g=gs
          report "Stalled center changed" severity failure;
      end if;
      held:=vo='1' and ro='0';ws:=wo;cs:=ctx;ss:=so;gs:=g;
      if vo='1' and ro='1' then
        s:=sample(got mod W,got/W);
        assert wo=framed(got,s.b) and eo=s.ev report "Raw metadata changed" severity failure;
        assert g=s.ev*(2**20)+work.stroke_math_pkg.source_guide(
          std_logic_vector(to_unsigned(s.s,24)),std_logic_vector(to_unsigned(s.b,24)))
          report "Original contour guide changed" severity failure;
        if (got mod W) mod 32=16 and (got/W) mod 32=16 then
          p:=(got mod W)/32+4*((got/W)/32);
          assert so=WANT_SURFACE(p) and ctx=WANT_CONTEXT(p)
            report "Region threshold case " & integer'image(p) & " measured " &
            integer'image(so) & " " & integer'image(ctx) & " expected " &
            integer'image(WANT_SURFACE(p)) & " " & integer'image(WANT_CONTEXT(p)) severity failure;
          checks:=checks+1;
        end if;
        got:=got+1;
      end if;
      if vi='0' or ri='1' then
        vi<='0';
        if sent<N and cyc mod 31>=4 then
          s:=sample(sent mod W,sent/W);wi<=framed(sent,s.b);si<=s.s;ei<=s.ev;vi<='1';
        end if;
      end if;
      if cyc mod 53<13 then ro<='0'; else ro<='1'; end if;
    end loop;
    assert checks=16 and sent=N severity failure;
    report "REGION THRESHOLD PASS 16 ideal boundary and spatial-support fields, 16384 original contour-guide transfers";
    finish;wait;
  end process;
end architecture;
