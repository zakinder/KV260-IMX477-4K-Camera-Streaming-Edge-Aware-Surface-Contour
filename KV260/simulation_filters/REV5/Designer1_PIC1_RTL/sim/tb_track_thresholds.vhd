library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

-- The three configurations test one control at a time. Every DUT sees the
-- same incoming RGB and guide and the same sink stalls.
entity tb_track_thresholds is end entity;
architecture test of tb_track_thresholds is
  constant W : positive := 64;
  constant H : positive := 32;
  constant N : natural := 2*W*H;
  type nlist_t is array(0 to 2) of natural;
  type rlist_t is array(0 to 2) of natural range 0 to 2**26-1;
  constant TR : nlist_t := (6,15,6);
  constant TC : nlist_t := (18,18,40);
  constant WANT_MEDIUM : rlist_t := (3618098,3617842,3618098);
  signal clk,rst_n,vi,ro : std_logic := '0';
  signal ris,vos : std_logic_vector(0 to 2);
  signal si : natural range 0 to 2**26-1 := 0;
  signal so : rlist_t;
  function input(i : natural) return natural is
    variable x : natural := i mod W;
    variable y : natural := (i/W) mod H;
    variable rgb : natural := 50*65793;
  begin
    if i<W*H then
      if x>=W/2 then rgb:=62*65793; end if;
      if x=W/2-2 and y=H/2 then rgb:=58*65536+54*256+50; end if;
    elsif x>=W/2 then rgb:=82*65793;
    end if;
    if i mod (W*H)=0 then rgb:=rgb+2**25; end if;
    if x=W-1 then rgb:=rgb+2**24; end if;
    return rgb;
  end function;
begin
  clk<=not clk after 5 ns;
  lanes : for i in 0 to 2 generate
  begin
    dut : entity work.portrait_stroke_axis generic map(W,H,TR(i),TC(i))
      port map(clk,rst_n,si,13+1024*24,vi,ris(i),so(i),vos(i),ro);
  end generate;
  process
    variable sent,got,cyc,x,y,medium_count,strong_count : natural := 0;
    variable held : boolean := false;
    variable old : rlist_t;
  begin
    for i in 1 to 3 loop wait until rising_edge(clk);end loop;
    rst_n<='1';ro<='1';
    while got<N loop
      wait until rising_edge(clk);cyc:=cyc+1;
      assert cyc<10*N report "Track threshold comparison timeout" severity failure;
      assert ris(0)=ris(1) and ris(1)=ris(2) and vos(0)=vos(1) and vos(1)=vos(2)
        report "Thresholds displaced handshakes" severity failure;
      if vi='1' and ris(0)='1' then sent:=sent+1;end if;
      if held then assert vos="111" and so=old report "Track outputs changed while stalled" severity failure;end if;
      held:=vos(0)='1' and ro='0';old:=so;
      if vos(0)='1' and ro='1' then
        x:=got mod W; y:=(got/W) mod H;
        for lane in so'range loop
          assert so(lane)/2**24=input(got)/2**24 report "Misaligned frame flags" severity failure;
        end loop;
        if got<W*H then
          -- Raw RGB (58,54,50), rank anchor (50,50,50) and a sustained
          -- response of 14 at the dot. Ink is zero with either threshold.
          assert so(0)=so(2) report "TC altered a medium field" severity failure;
          if x=W/2-2 and y=H/2 then
            assert so=WANT_MEDIUM report "Unexpected rank-merge color" severity failure;
            medium_count:=medium_count+1;
          end if;
        else
          assert so(0)=so(1) report "TR altered ink on a clean monotone step" severity failure;
          assert so(2)=input(got) report "High TC produced ink on the 32-code step" severity failure;
          if x=W/2-2 then
            assert so(0)<input(got) report "Missing contour with TC=18" severity failure;
            strong_count:=strong_count+1;
          end if;
        end if;
        got:=got+1;
      end if;
      if vi='0' or ris(0)='1' then
        vi<='0';
        if sent<N and cyc mod 31>=4 then si<=input(sent);vi<='1';end if;
      end if;
      if cyc mod 43<9 then ro<='0';else ro<='1';end if;
    end loop;
    assert sent=N and medium_count=1 and strong_count=H severity failure;
    report "TRACK THRESHOLDS PASS three independent TR/TC configurations, two consecutive stalled frames";
    finish;wait;
  end process;
end architecture;
