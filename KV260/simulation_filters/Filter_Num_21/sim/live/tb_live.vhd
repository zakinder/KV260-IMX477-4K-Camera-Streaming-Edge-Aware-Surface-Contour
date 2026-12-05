library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_live is
  generic (W : positive := 64; H : positive := 48);
end entity;

architecture bench of tb_live is
  constant P : positive := W*H;
  constant N : positive := 3*P;
  type bytes is file of character;
  subtype rgb is std_logic_vector(23 downto 0);
  signal clk, rstn, iv, ir, iu, il, ov, ordy, ou, ol : std_logic := '0';
  signal bv, br, bu, bl : std_logic;
  signal din, dout : std_logic_vector(29 downto 0);
  signal base : rgb;
  signal done : boolean := false;
  signal gaps : natural := 0;

  function bit_of(v : boolean) return std_logic is
  begin
    if v then return '1'; else return '0'; end if;
  end;

  procedure read_rgb(file f : bytes; variable v : out rgb) is
    variable c : character;
  begin
    for i in 2 downto 0 loop
      assert not endfile(f) report "Premature end of test vector" severity failure;
      read(f,c);
      v(8*i+7 downto 8*i) := std_logic_vector(to_unsigned(character'pos(c),8));
    end loop;
  end;

  procedure check_beat(file f : bytes; idx : natural; data : rgb; sof, eol : std_logic) is
    variable expected : rgb;
  begin
    assert idx<N and sof=bit_of(idx mod P=0) and eol=bit_of(idx mod W=W-1)
      report "Frame or line marker mismatch at beat " & integer'image(idx) severity failure;
    read_rgb(f,expected);
    assert data=expected report "Pixel mismatch at beat " & integer'image(idx) &
      " actual=" & to_hstring(data) & " expected=" & to_hstring(expected) severity failure;
  end;
begin
  clk <= not clk after 5 ns;
  rstn <= '1' after 40 ns;
  dut: entity work.designer10_fusion_axis
    generic map (G_WIDTH=>W, G_HEIGHT=>H)
    port map (aclk=>clk, aresetn=>rstn, s_axis_tdata=>din, s_axis_tvalid=>iv,
      s_axis_tready=>ir, s_axis_tuser=>iu, s_axis_tlast=>il, s_axis_meter_only=>'0',
      m_axis_tdata=>dout, m_axis_tvalid=>ov, m_axis_tready=>ordy, m_axis_tuser=>ou, m_axis_tlast=>ol,
      base_tdata=>base, base_tvalid=>bv, base_tready=>br, base_tuser=>bu, base_tlast=>bl);

  source: process
    file src : bytes open read_mode is "input.rgb";
    variable data : rgb;
    variable rng : unsigned(15 downto 0) := x"579B";
  begin
    wait until rstn='1';
    for i in 0 to N-1 loop
      rng := rng(14 downto 0) & (rng(15) xor rng(13) xor rng(12) xor rng(10));
      if rng(2 downto 0)="000" then
        iv<='0'; gaps<=gaps+1; wait until rising_edge(clk);
      end if;
      read_rgb(src,data);
      din <= data(23 downto 16) & "00" & data(15 downto 8) & "00" & data(7 downto 0) & "00";
      iv <= '1'; iu<=bit_of(i mod P=0); il<=bit_of(i mod W=W-1);
      wait until rising_edge(clk) and ir='1';
    end loop;
    assert endfile(src) severity failure;
    iv<='0'; iu<='0'; il<='0'; done<=true;
    wait;
  end process;

  sink: process(clk)
    variable rng : unsigned(15 downto 0) := x"ACE1";
  begin
    if rising_edge(clk) and rstn='1' then
      rng := rng(14 downto 0) & (rng(15) xor rng(13) xor rng(12) xor rng(10));
      ordy<=bit_of(rng(2 downto 1)/="00");
    end if;
  end process;

  score: process(clk)
    file base_ref : bytes open read_mode is "expected_base.rgb";
    file out_ref : bytes open read_mode is "expected_final.rgb";
    variable nbase, nout, accepted, cycles, drain, stalls : natural := 0;
    variable base_wait, out_wait : boolean := false;
    variable base_hold : std_logic_vector(25 downto 0);
    variable out_hold : std_logic_vector(31 downto 0);
  begin
    if rising_edge(clk) and rstn='1' then
      cycles:=cycles+1;
      assert cycles < 500000 report "Live stream timeout" severity failure;
      if iv='1' and ir='1' then accepted:=accepted+1; end if;
      if base_wait then
        assert bv='1' and base & bu & bl=base_hold report "Base changed on stall" severity failure;
      end if;
      if out_wait then
        assert ov='1' and dout & ou & ol=out_hold report "Final output changed on stall" severity failure;
      end if;
      base_wait:=bv='1' and br='0'; base_hold:=base & bu & bl;
      out_wait:=ov='1' and ordy='0'; out_hold:=dout & ou & ol;
      if out_wait then stalls:=stalls+1; end if;
      if bv='1' and br='1' then
        check_beat(base_ref,nbase,base,bu,bl); nbase:=nbase+1;
      end if;
      if ov='1' and ordy='1' then
        assert dout(21 downto 20)="00" and dout(11 downto 10)="00" and dout(1 downto 0)="00"
          report "Low RGB10 bits changed" severity failure;
        check_beat(out_ref,nout,dout(29 downto 22) & dout(19 downto 12) & dout(9 downto 2),ou,ol);
        nout:=nout+1;
      end if;
      if done and nout=N and nbase=N then
        drain:=drain+1;
        if drain=128 then
          assert accepted=N and endfile(out_ref) and endfile(base_ref) and gaps>0 and stalls>0 severity failure;
          report "LIVE_PASS inputs=" & integer'image(accepted) & " base=" & integer'image(nbase) &
            " final=" & integer'image(nout) & " bubbles=" & integer'image(gaps) &
            " output_stalls=" & integer'image(stalls) & " cycles=" & integer'image(cycles);
          finish(0);
        end if;
      end if;
    end if;
  end process;
end architecture;
