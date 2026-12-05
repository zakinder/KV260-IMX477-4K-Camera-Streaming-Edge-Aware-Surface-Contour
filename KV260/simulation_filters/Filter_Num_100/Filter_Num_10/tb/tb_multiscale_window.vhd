library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.pic2_types.all;
use work.video_tap_layout.all;

-- Exercise programmable offsets unused by the portrait core as well as its
-- four outer luminance lanes. Adjacent frames use different pixel values.
entity tb_multiscale_window is
  generic (G_WIDTH : positive := 20; G_HEIGHT : positive := 18);
end entity;

architecture test of tb_multiscale_window is
  constant RADIUS : positive := 6;
  constant SIDE : positive := 2*RADIUS+1;
  constant PIXELS : positive := G_WIDTH*G_HEIGHT;
  function coordinates(horizontal : boolean) return offsets_t is
    variable result : offsets_t(0 to SIDE*SIDE-1);
  begin
    for i in result'range loop
      if horizontal then result(i) := (i mod SIDE)-RADIUS;
      else result(i) := i/SIDE-RADIUS;
      end if;
    end loop;
    return result;
  end function;
  constant RGB_X : offsets_t := coordinates(true);
  constant RGB_Y : offsets_t := coordinates(false);
  constant FAR_X : offsets_t := (0,-4,4,0);
  constant FAR_Y : offsets_t := (-4,0,0,4);

  function sample(x,y : integer; frame : natural) return rgb_t is
    variable c,r : natural;
  begin
    c := clamp(x,0,G_WIDTH-1);
    r := clamp(y,0,G_HEIGHT-1);
    return ((13*c+23*r+123*frame) mod 256,
            (41*c+11*r+65*frame) mod 256,
            (53*c+61*r+27*frame) mod 256);
  end function;

  signal clk : std_logic := '0';
  signal resetn, s_valid, s_ready, s_sof, s_eol : std_logic := '0';
  signal m_valid, m_ready, m_sof, m_eol : std_logic := '0';
  signal input : std_logic_vector(23 downto 0);
  signal rgb : std_logic_vector(24*RGB_X'length-1 downto 0);
  signal y_taps : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 5 ns;
  dut : entity work.axis_multiscale_window
    generic map (G_WIDTH=>G_WIDTH,G_HEIGHT=>G_HEIGHT,G_MAX_RADIUS=>RADIUS,
                 G_RGB_X=>RGB_X,G_RGB_Y=>RGB_Y,G_LUMA_X=>FAR_X,G_LUMA_Y=>FAR_Y)
    port map (aclk=>clk,aresetn=>resetn,active_width=>std_logic_vector(to_unsigned(G_WIDTH,16)),
              active_height=>std_logic_vector(to_unsigned(G_HEIGHT,16)),s_axis_tdata=>input,
              s_axis_tvalid=>s_valid,s_axis_tready=>s_ready,s_axis_tuser=>s_sof,s_axis_tlast=>s_eol,
              m_rgb=>rgb,m_luma=>y_taps,m_valid=>m_valid,m_ready=>m_ready,m_sof=>m_sof,m_eol=>m_eol);

  frames : process
    variable sent, received, cycles, x, y, frame : natural := 0;
    variable input_stalled, output_stalled : boolean := false;
    variable held_rgb : std_logic_vector(rgb'range);
    variable held_y : std_logic_vector(y_taps'range);
    variable held_sof, held_eol : std_logic;
    variable expected : rgb_t;
  begin
    wait until falling_edge(clk);
    resetn <= '1';
    while received<2*PIXELS loop
      if not input_stalled then
        if sent<2*PIXELS and cycles mod 5/=1 then
          s_valid <= '1';
          input <= std_logic_vector(to_unsigned(pack(sample(sent mod G_WIDTH,
                   (sent/G_WIDTH) mod G_HEIGHT,sent/PIXELS)),24));
          if sent mod PIXELS=0 then s_sof<='1'; else s_sof<='0'; end if;
          if sent mod G_WIDTH=G_WIDTH-1 then s_eol<='1'; else s_eol<='0'; end if;
        else
          s_valid <= '0';
        end if;
      end if;
      if cycles mod 7<4 then m_ready<='1'; else m_ready<='0'; end if;
      wait until rising_edge(clk);

      if output_stalled then
        assert m_valid='1' and rgb=held_rgb and y_taps=held_y and m_sof=held_sof and m_eol=held_eol
          report "Window changed under backpressure" severity failure;
      end if;
      output_stalled := m_valid='1' and m_ready='0';
      held_rgb := rgb; held_y := y_taps; held_sof := m_sof; held_eol := m_eol;
      input_stalled := s_valid='1' and s_ready='0';
      if s_valid='1' and s_ready='1' then sent:=sent+1; end if;

      if m_valid='1' and m_ready='1' then
        x:=received mod G_WIDTH; y:=(received/G_WIDTH) mod G_HEIGHT; frame:=received/PIXELS;
        assert (m_sof='1')=(received mod PIXELS=0) and (m_eol='1')=(x=G_WIDTH-1)
          report "Incorrect output marker" severity failure;
        for i in RGB_X'range loop
          expected := sample(x+RGB_X(i),y+RGB_Y(i),frame);
          assert to_integer(unsigned(rgb(24*i+23 downto 24*i)))=pack(expected)
            report "RGB offset mismatch at pixel " & integer'image(received) &
                   ", tap " & integer'image(i) severity failure;
        end loop;
        for i in FAR_X'range loop
          expected := sample(x+FAR_X(i),y+FAR_Y(i),frame);
          assert to_integer(unsigned(y_taps(8*i+7 downto 8*i)))=luma(expected)
            report "Luma offset mismatch at pixel " & integer'image(received) &
                   ", tap " & integer'image(i) severity failure;
        end loop;
        received := received+1;
      end if;
      wait until falling_edge(clk);
      cycles := cycles+1;
      assert cycles<20*(G_WIDTH+RADIUS)*(G_HEIGHT+RADIUS)+50
        report "Window handshaking timed out" severity failure;
    end loop;
    assert sent=2*PIXELS severity failure;
    report "PASS: all 169 RGB offsets and four luminance offsets on two " &
           integer'image(G_WIDTH) & " x " & integer'image(G_HEIGHT) & " frames";
    stop;
    wait;
  end process;
end architecture;
