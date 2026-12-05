-- Binary files contain exactly three octets R,G,B per pixel, in row-major order.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_fusion is
  generic (
    G_WIDTH  : positive := 2048;
    G_HEIGHT : positive := 1152;
    G_SMOOTH_PAIRS : integer range 1 to 2 := 2;
    G_STALLS : boolean  := false;
    G_INPUT  : string   := "input.rgb";
    G_BASE   : string   := "base.rgb";
    G_RESULT : string   := "result.rgb"
  );
end entity;

architecture sim of tb_fusion is
  constant PIXELS : positive := G_WIDTH * G_HEIGHT;
  type byte_file is file of character;
  signal clk : std_logic := '0';
  signal rstn : std_logic := '0';
  signal iv, ir, iu, il, meter : std_logic := '0';
  signal ov, ory, ou, ol : std_logic := '0';
  signal bv, br, bu, bl : std_logic;
  signal din, dout : std_logic_vector(29 downto 0);
  signal base : std_logic_vector(23 downto 0);
  signal src_done : boolean := false;

  function marker(value : boolean) return std_logic is
  begin
    if value then return '1'; else return '0'; end if;
  end function;

  procedure put_rgb(file dest : byte_file; p : std_logic_vector(23 downto 0)) is
  begin
    assert not is_x(p) report "Unknown data on an accepted pixel" severity failure;
    for ch in 2 downto 0 loop
      write(dest, character'val(to_integer(unsigned(p(8*ch+7 downto 8*ch)))));
    end loop;
  end procedure;
begin
  clk <= not clk after 5 ns;
  rstn <= '1' after 40 ns;
  dut : entity work.designer10_fusion_axis
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT, G_SMOOTH_PAIRS => G_SMOOTH_PAIRS)
    port map (aclk => clk, aresetn => rstn, s_axis_tvalid => iv,
              s_axis_tready => ir, s_axis_tuser => iu, s_axis_tlast => il,
              s_axis_tdata => din, s_axis_meter_only => meter,
              m_axis_tvalid => ov, m_axis_tready => ory, m_axis_tuser => ou,
              m_axis_tlast => ol, m_axis_tdata => dout, base_tdata => base,
              base_tvalid => bv, base_tready => br, base_tuser => bu, base_tlast => bl);

  source : process
    file src : byte_file;
    variable p : std_logic_vector(29 downto 0);
    variable c : character;
    variable state : unsigned(15 downto 0) := x"579B";
  begin
    wait until rstn='1';
    for pass in 0 to 1 loop
      file_open(src,G_INPUT,read_mode);
      meter <= marker(pass=0);
      for y in 0 to G_HEIGHT-1 loop
        for x in 0 to G_WIDTH-1 loop
          if G_STALLS then
            state := state(14 downto 0) & (state(15) xor state(13) xor state(12) xor state(10));
            if state(2 downto 0)="000" then
              iv <= '0'; wait until rising_edge(clk);
            end if;
          end if;
          for ch in 2 downto 0 loop
            assert not endfile(src) report "Input RGB file ends before raster is complete" severity failure;
            read(src,c);
            p(10*ch+9 downto 10*ch) :=
              std_logic_vector(to_unsigned(character'pos(c),8)) & "00";
          end loop;
          iv <= '1'; din <= p; iu <= marker(x=0 and y=0); il <= marker(x=G_WIDTH-1);
          loop wait until rising_edge(clk); exit when ir='1'; end loop;
        end loop;
      end loop;
      assert endfile(src) report "Extra pixels in input RGB file" severity failure;
      file_close(src);
    end loop;
    iv <= '0'; iu <= '0'; il <= '0'; src_done <= true;
    wait;
  end process;

  sink_ready : process(clk)
    variable state : unsigned(15 downto 0) := x"ACE1";
  begin
    if rising_edge(clk) then
      if rstn='0' then
        ory <= '0';
      elsif G_STALLS then
        state := state(14 downto 0) & (state(15) xor state(13) xor state(12) xor state(10));
        ory <= marker(state(2 downto 1)/="00");
      else
        ory <= '1';
      end if;
    end if;
  end process;

  capture : process(clk)
    file bfile : byte_file open write_mode is G_BASE;
    file ofile : byte_file open write_mode is G_RESULT;
    variable nb, no, watch, silent, accepted_in : natural := 0;
    variable was_stalled, base_stalled : boolean := false;
    variable prev_out : std_logic_vector(31 downto 0);
    variable prev_base : std_logic_vector(25 downto 0);
  begin
    if rising_edge(clk) and rstn='1' then
      watch := watch + 1;
      assert watch < 20*PIXELS+1024*G_WIDTH+100000
        report "Simulation timeout before both complete captures and frame drain" severity failure;
      if iv='1' and ir='1' then accepted_in:=accepted_in+1; end if;
      if was_stalled then
        assert ov='1' and dout & ou & ol = prev_out
          report "Output changed while stalled" severity failure;
      end if;
      if base_stalled then
        assert bv='1' and base & bu & bl = prev_base
          report "Base output changed while stalled" severity failure;
      end if;
      was_stalled:=ov='1' and ory='0'; prev_out:=dout & ou & ol;
      base_stalled:=bv='1' and br='0'; prev_base:=base & bu & bl;
      if bv='1' and br='1' then
        assert accepted_in > PIXELS report "Metering-only frame escaped base" severity failure;
        assert nb < PIXELS report "Extra Filter 3 output beat" severity failure;
        assert bu=marker(nb=0) and bl=marker(nb mod G_WIDTH=G_WIDTH-1)
          report "Filter 3 frame marker error at index " & integer'image(nb) severity failure;
        put_rgb(bfile,base); nb:=nb+1;
      end if;
      if ov='1' and ory='1' then
        assert no < PIXELS report "Extra output beat" severity failure;
        assert ou=marker(no=0) and ol=marker(no mod G_WIDTH=G_WIDTH-1)
          report "Output marker error at index " & integer'image(no) severity failure;
        assert dout(21 downto 20)="00" and dout(11 downto 10)="00" and dout(1 downto 0)="00"
          report "Unexpected nonzero low RGB10 bits" severity failure;
        put_rgb(ofile,dout(29 downto 22) & dout(19 downto 12) & dout(9 downto 2)); no:=no+1;
        if no mod (256*G_WIDTH)=0 then
          report "Rows captured: " & integer'image(no/G_WIDTH) severity note;
        end if;
      end if;
      if no=PIXELS and nb=PIXELS and src_done then
        silent:=silent+1;
        if silent=32 then
          assert accepted_in=2*PIXELS report "Input transaction count mismatch" severity failure;
          file_close(bfile); file_close(ofile);
          report "FUSION_CAPTURE_OK pixels=" & integer'image(no) & " total_cycles=" & integer'image(watch)
            severity note;
          finish(0);
        end if;
      end if;
    end if;
  end process;
end architecture;
