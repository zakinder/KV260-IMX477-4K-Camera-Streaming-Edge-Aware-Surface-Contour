library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

-- Board-facing protocol regression. sim/run_stream_checks.py compares every
-- transferred RGB10 word from the continuous and randomly stalled runs.
entity tb_flatten3_stream is
  generic (
    G_STRESS : boolean := true;
    G_DUMP   : string := "stream.hex"
  );
end entity;

architecture test of tb_flatten3_stream is
  constant MAX_WIDTH  : positive := 53;
  constant MAX_HEIGHT : positive := 23;
  type sizes_t is array (natural range <>) of positive;
  constant WIDTHS  : sizes_t := (19, 37, 11, 1, 8, 3, 17, 1, 53, 23, 37, 31, 31);
  constant HEIGHTS : sizes_t := ( 5, 19,  9, 1, 5, 1,  6, 9, 23, 13, 19, 17, 17);
  constant BAD_WIDTH_FRAME : natural := 6;
  constant ORIGINAL_FRAME  : natural := 1;
  constant REPEATED_FRAME  : natural := 10;

  subtype word_t is std_logic_vector(31 downto 0);
  signal clk, reset_n, checking, done : std_logic := '0';
  signal enable, filtered : std_logic := '0';
  signal dimensions, input_data, output_data : word_t := (others => '0');
  signal input_valid, input_ready, input_sof, input_eol : std_logic := '0';
  signal output_valid, output_ready, output_sof, output_eol : std_logic := '0';

  function bypass(frame : natural) return boolean is
  begin
    return frame = 0 or frame = 4 or frame = BAD_WIDTH_FRAME;
  end function;

  function stimulus(frame, pixel : natural) return word_t is
    variable r, g, b, padding, pattern : natural;
  begin
    if frame = 11 then return x"0D6913E5"; end if;
    if frame = 12 then return x"25AA5543"; end if;
    if frame = REPEATED_FRAME then pattern := ORIGINAL_FRAME; else pattern := frame; end if;
    r := (pixel*97 + pattern*19 + pixel/4) mod 1024;
    g := (pixel*11 + pattern*173 + (pixel*pixel mod 991)) mod 1024;
    b := (pixel*89 + pattern*59 + pixel/3) mod 1024;
    padding := (pixel/2 + pattern) mod 4;
    return std_logic_vector(to_unsigned(padding,2) & to_unsigned(r,10) &
                            to_unsigned(g,10) & to_unsigned(b,10));
  end function;

  function next_lfsr(n : unsigned(15 downto 0)) return unsigned is
  begin
    return n(14 downto 0) & (n(15) xor n(13) xor n(12) xor n(10));
  end function;
begin
  clk <= not clk after 5 ns;
  dut : entity work.axis_flatten3
    generic map (G_MAX_WIDTH => MAX_WIDTH, G_MAX_HEIGHT => MAX_HEIGHT, DATA_WIDTH => 32)
    port map (
      aclk => clk, aresetn => reset_n, enable => enable, dimensions => dimensions,
      s_axis_tdata => input_data, s_axis_tvalid => input_valid, s_axis_tready => input_ready,
      s_axis_tuser => input_sof, s_axis_tlast => input_eol,
      m_axis_tdata => output_data, m_axis_tvalid => output_valid, m_axis_tready => output_ready,
      m_axis_tuser => output_sof, m_axis_tlast => output_eol, filtered => filtered
    );

  source : process
    variable rng : unsigned(15 downto 0) := x"C581";
    procedure send_pixel(frame, w, h, pixel : natural; enable_at_sof : std_logic) is
    begin
      rng := next_lfsr(rng);
      if G_STRESS and rng(1 downto 0) = "01" then
        input_valid <= '0';
        input_sof <= '0';
        input_eol <= '0';
        wait until rising_edge(clk);
      end if;
      input_valid <= '1';
      input_data <= stimulus(frame, pixel);
      if pixel = 0 then
        input_sof <= '1';
        enable <= enable_at_sof;
        if frame = BAD_WIDTH_FRAME then dimensions <= std_logic_vector(to_unsigned(h,16)) & x"0000";
        else dimensions <= std_logic_vector(to_unsigned(h,16) & to_unsigned(w,16));
        end if;
      else
        -- Changes after SOF must leave the accepted frame configuration intact.
        input_sof <= '0';
        enable <= not enable_at_sof;
        dimensions <= x"00010001";
      end if;
      if pixel mod w = w-1 then input_eol <= '1'; else input_eol <= '0'; end if;
      loop
        wait until rising_edge(clk);
        exit when input_ready = '1';
      end loop;
    end procedure;
    variable frame_enable : std_logic;
  begin
    for cycle in 1 to 5 loop wait until rising_edge(clk); end loop;
    reset_n <= '1';
    -- Abandon an active filtered frame, then immediately start the sequence.
    for pixel in 0 to 19*17-1 loop send_pixel(99,19,23,pixel,'1'); end loop;
    reset_n <= '0';
    input_valid <= '0';
    input_sof <= '0';
    input_eol <= '0';
    enable <= '0';
    for cycle in 1 to 4 loop wait until rising_edge(clk); end loop;
    reset_n <= '1';
    checking <= '1';

    for frame in WIDTHS'range loop
      if bypass(frame) and frame /= BAD_WIDTH_FRAME then frame_enable := '0';
      else frame_enable := '1';
      end if;
      for pixel in 0 to WIDTHS(frame)*HEIGHTS(frame)-1 loop
        send_pixel(frame, WIDTHS(frame), HEIGHTS(frame), pixel, frame_enable);
      end loop;
    end loop;
    input_valid <= '0';
    input_sof <= '0';
    input_eol <= '0';
    done <= '1';
    wait;
  end process;

  sink : process(clk)
    variable rng : unsigned(15 downto 0) := x"9C87";
    variable cycle : natural := 0;
  begin
    if rising_edge(clk) then
      cycle := cycle + 1;
      rng := next_lfsr(rng);
      if reset_n = '0' or (G_STRESS and (rng(1 downto 0) = "00" or cycle mod 53 < 16)) then
        output_ready <= '0';
      else
        output_ready <= '1';
      end if;
    end if;
  end process;

  monitor : process
    file dump : text open write_mode is G_DUMP;
    variable linebuf : line;
    type saved_frame_t is array (0 to WIDTHS(ORIGINAL_FRAME)*HEIGHTS(ORIGINAL_FRAME)-1) of word_t;
    variable saved_frame : saved_frame_t;
    variable frame, pixel, cycles, drained, stalled_cycles, changes, transfers : natural := 0;
    variable held : boolean := false;
    variable held_word, flat_word, previous_flat : word_t;
    variable held_sof, held_eol, held_mode : std_logic;
  begin
    wait until rising_edge(clk);
    cycles := cycles + 1;
    assert cycles < 100000 report "AXI stream watchdog" severity failure;
    if reset_n = '1' and checking = '1' then
      if held then
        assert output_valid = '1' and output_data = held_word and output_sof = held_sof and
               output_eol = held_eol and filtered = held_mode
          report "Blocked AXI output changed" severity failure;
      end if;
      held := output_valid = '1' and output_ready = '0';
      if held then
        held_word := output_data;
        held_sof := output_sof;
        held_eol := output_eol;
        held_mode := filtered;
        stalled_cycles := stalled_cycles + 1;
      end if;
      if output_valid = '1' and output_ready = '1' then
        assert frame < WIDTHS'length report "Unexpected output after last frame" severity failure;
        assert not is_x(output_data) report "Unknown output word" severity failure;
        assert (output_sof = '1') = (pixel = 0) and
               (output_eol = '1') = (pixel mod WIDTHS(frame) = WIDTHS(frame)-1)
          report "SOF or EOL misplaced" severity failure;
        assert (filtered = '0') = bypass(frame) report "Incorrect frame mode" severity failure;
        if bypass(frame) then
          assert output_data = stimulus(frame,pixel) report "Bypass changed data" severity failure;
        else
          assert output_data(31 downto 30) = "00" and output_data(21 downto 20) = "00" and
                 output_data(11 downto 10) = "00" and output_data(1 downto 0) = "00"
            report "Incorrect filtered RGB10 padding" severity failure;
          if output_data(29 downto 22) /= stimulus(frame,pixel)(29 downto 22) then
            changes := changes + 1;
          end if;
        end if;
        if frame = ORIGINAL_FRAME then
          saved_frame(pixel) := output_data;
        elsif frame = REPEATED_FRAME then
          assert output_data = saved_frame(pixel) report "Prior frame affected current frame" severity failure;
        elsif frame >= 11 then
          if pixel = 0 then
            flat_word := output_data;
            if frame = 11 then previous_flat := flat_word;
            else assert flat_word /= previous_flat report "Distinct flat fields collapsed" severity failure;
            end if;
          end if;
          assert output_data = flat_word report "Non-uniform flat-field border" severity failure;
        end if;
        hwrite(linebuf,output_data);
        writeline(dump,linebuf);
        transfers := transfers + 1;
        pixel := pixel + 1;
        if pixel = WIDTHS(frame)*HEIGHTS(frame) then frame := frame + 1; pixel := 0; end if;
      end if;
      if frame = WIDTHS'length and done = '1' then
        drained := drained + 1;
        if drained = 50 then
          assert changes > 0 and (not G_STRESS or stalled_cycles > 0)
            report "No active filter or stall coverage" severity failure;
          report "PASS: " & integer'image(frame) & " frames, " & integer'image(transfers) &
                 " transfers, " & integer'image(stalled_cycles) & " stalled output cycles";
          finish;
        end if;
      end if;
    else
      held := false;
    end if;
  end process;
end architecture;
