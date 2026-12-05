-- File-driven harness for the supplied Filter 20 RGB stream.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.painterly_matte_pkg.all;
use work.jpeg_reader_pkg.all;
use work.bmp_writer_pkg.all;

entity tb_matte_jpeg is
  generic (
    G_INPUT       : string   := "images/PIC1.JPG";
    G_OUTPUT      : string   := "results/PIC1_filtered.bmp";
    G_DECODED_BMP : string   := ""; -- optional reference-model input
    G_WIDTH       : positive := 2048;
    G_HEIGHT      : positive := 1152
  );
end entity;

architecture bench of tb_matte_jpeg is
  constant H_BLANK : positive := 12;
  constant N_PIXELS : positive := G_WIDTH * G_HEIGHT;
  constant MAX_CYCLES : positive := (G_WIDTH + H_BLANK) * (G_HEIGHT + 16) + 200;
  signal clk : std_logic := '0';
  signal rst_l : std_logic := '0';
  signal test_passed : std_logic := '0';
  signal source, sink : rgb_stream_t := RGB_STREAM_IDLE;
begin
  clk <= not clk after 2 ns when test_passed = '0' else '0';

  dut : entity work.painterly_matte_filter_top
    generic map (
      IMG_WIDTH => G_WIDTH, IMG_HEIGHT => G_HEIGHT,
      MAX_LINE_WIDTH => G_WIDTH, H_BLANK_FLUSH => H_BLANK
    )
    port map (clk => clk, rst_l => rst_l, iRgb => source, oRgb => sink);

  drive : process
    variable pixels : frame_ptr;
    variable w, h : natural;
    variable rgb : work.pic2_types.rgb_t;
    variable beat : rgb_stream_t;
  begin
    read_jpeg(G_INPUT, pixels, w, h);
    assert w = G_WIDTH and h = G_HEIGHT and w >= 4 and h >= 4
      report "JPEG dimensions disagree with the DUT or are smaller than 4x4" severity failure;
    if G_DECODED_BMP /= "" then
      write_frame(G_DECODED_BMP, pixels, w, h);
    end if;
    for k in 1 to 10 loop wait until rising_edge(clk); end loop;
    rst_l <= '1';
    wait until rising_edge(clk);
    for y in 0 to h - 1 loop
      for x in 0 to w - 1 loop
        rgb := work.pic2_types.unpack(pixels(y*w+x));
        beat := RGB_STREAM_IDLE;
        beat.red := to_unsigned(rgb(0), 8);
        beat.green := to_unsigned(rgb(1), 8);
        beat.blue := to_unsigned(rgb(2), 8);
        beat.valid := '1';
        if x = 0 and y = 0 then beat.sof := '1'; end if;
        if x = w-1 then
          beat.eol := '1';
          if y = h-1 then beat.eof := '1'; end if;
        end if;
        source <= beat;
        wait until rising_edge(clk);
      end loop;
      source <= RGB_STREAM_IDLE;
      for k in 1 to H_BLANK loop wait until rising_edge(clk); end loop;
    end loop;
    deallocate(pixels);
    wait;
  end process;

  capture : process
    file dst : bmp_file_t;
    variable n, lines, cycles : natural := 0;
    variable rgb : work.pic2_types.rgb_t;
  begin
    wait until rst_l = '1';
    file_open(dst, G_OUTPUT, write_mode);
    bmp_header(dst, G_WIDTH, G_HEIGHT);
    while n < N_PIXELS loop
      wait until rising_edge(clk);
      cycles := cycles + 1;
      assert cycles <= MAX_CYCLES report "Timed out waiting for the RTL output frame" severity failure;
      if sink.valid = '1' then
        assert not is_x(std_logic_vector(sink.red) & std_logic_vector(sink.green) &
                        std_logic_vector(sink.blue) & sink.sof & sink.eol & sink.eof) report "Undefined data on valid output" severity failure;
        assert (sink.sof = '1') = (n = 0) report "Output SOF misaligned" severity failure;
        assert (sink.eol = '1') = ((n mod G_WIDTH) = G_WIDTH-1) report "Output EOL misaligned" severity failure;
        assert (sink.eof = '1') = (n = N_PIXELS-1) report "Output EOF misaligned" severity failure;
        rgb := (to_integer(sink.red), to_integer(sink.green), to_integer(sink.blue));
        bmp_pixel(dst, work.pic2_types.pack(rgb));
        if sink.eol = '1' then
          bmp_end_line(dst, G_WIDTH);
          lines := lines + 1;
          if (lines mod 128) = 0 or lines = G_HEIGHT then
            report G_INPUT & " - RTL rows written " & integer'image(lines) & "/" & integer'image(G_HEIGHT);
          end if;
        end if;
        n := n + 1;
      end if;
    end loop;
    file_close(dst);
    for k in 1 to H_BLANK loop
      wait until rising_edge(clk);
      assert sink.valid = '0' report "Extra RTL output after EOF" severity failure;
    end loop;
    report "PASS: " & integer'image(n) & " RTL pixels written";
    test_passed <= '1';
    wait;
  end process;
end architecture;
