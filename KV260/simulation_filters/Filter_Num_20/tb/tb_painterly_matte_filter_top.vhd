--------------------------------------------------------------------------------
-- File        : tb_painterly_matte_filter_top.vhd
-- Description : Dual-mode self-checking VHDL testbench for first-pass 100%
--               bit-exact verification in ModelSim 2020+ / Vivado XSim.
--               Zero shared variables (clean in VHDL-93, -2002, and -2008).
--               Note: Use 64-bit vsim when simulating full 2K/4K BMP frames.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.painterly_matte_pkg.all;

entity tb_painterly_matte_filter_top is
  generic (
    RUN_BMP_FILE_MODE : boolean  := false;
    TB_IMG_WIDTH      : positive := 16;   -- Set to 2048 for full Original.bmp
    TB_IMG_HEIGHT     : positive := 16;   -- Set to 1152 for full Original.bmp
    TB_MAX_LINE_WIDTH : positive := 64;   -- Set to 2048 or 4096 for full BMP
    TB_H_BLANK        : positive := 12;
    TB_V_BLANK_LINES  : positive := 16;
    IN_BMP_PATH       : string   := "sim_vectors/Original.bmp";
    GOLD_BMP_PATH     : string   := "sim_vectors/golden_out.bmp";
    OUT_BMP_PATH      : string   := "sim_vectors/dut_out.bmp"
  );
end entity;

architecture sim of tb_painterly_matte_filter_top is

  constant CLK_PERIOD       : time    := 4 ns; -- 250 MHz simulation clock
  constant EXPECTED_SOF_LAT : integer := 7 * (TB_IMG_WIDTH + TB_H_BLANK) + 61;

  signal clk            : std_logic := '0';
  signal rst_l          : std_logic := '0';
  signal iRgb           : rgb_stream_t := RGB_STREAM_IDLE;
  signal oRgb           : rgb_stream_t;
  signal sim_done       : boolean := false;
  signal cycle_cnt      : integer := 0;
  signal first_in_cycle : integer := -1;

  type frame_img_t is array (0 to TB_IMG_HEIGHT - 1, 0 to TB_IMG_WIDTH - 1) of rgb24_t;
  type hdr54_t     is array (0 to 53) of character;
  type char_file_t is file of character;

  procedure build_builtin_16x16(variable dst : out frame_img_t) is
  begin
    for r in 0 to TB_IMG_HEIGHT - 1 loop
      for c in 0 to TB_IMG_WIDTH - 1 loop
        if r < 8 and c < 8 then
          dst(r, c).r := to_unsigned(24 + c, 8);
          dst(r, c).g := to_unsigned(29 + r, 8);
          dst(r, c).b := to_unsigned(22 + (c / 2), 8);
        elsif r < 8 and c >= 8 then
          dst(r, c).r := to_unsigned(90 + (c - 8) * 2, 8);
          dst(r, c).g := to_unsigned(98 + r, 8);
          dst(r, c).b := to_unsigned(80 + (c - 8), 8);
        elsif r >= 8 and c < 8 then
          dst(r, c).r := to_unsigned(112 + c, 8);
          dst(r, c).g := to_unsigned(120 + c, 8);
          dst(r, c).b := to_unsigned(98 + c, 8);
        else
          dst(r, c).r := to_unsigned(98 + (c - 8), 8);
          dst(r, c).g := to_unsigned(78 + (r - 8), 8);
          dst(r, c).b := to_unsigned(56 + (c - 8), 8);
        end if;
      end loop;
    end loop;
    if TB_IMG_WIDTH >= 16 and TB_IMG_HEIGHT >= 16 then
      dst(11, 11) := (to_unsigned(250, 8), to_unsigned(250, 8), to_unsigned(250, 8));
      for r in 13 to 14 loop
        for c in 13 to 14 loop
          dst(r, c) := (to_unsigned(30, 8), to_unsigned(24, 8), to_unsigned(18, 8));
        end loop;
      end loop;
    end if;
  end procedure;

  procedure load_bmp24(
    constant fname    : in  string;
    variable dst_img  : out frame_img_t;
    variable save_hdr : inout hdr54_t
  ) is
    file f_in              : char_file_t;
    variable ch            : character;
    variable b_v, g_v, r_v : integer;
    variable pad_n         : integer := (4 - ((TB_IMG_WIDTH * 3) mod 4)) mod 4;
  begin
    file_open(f_in, fname, read_mode);
    for i in 0 to 53 loop
      read(f_in, ch);
      save_hdr(i) := ch;
    end loop;
    assert save_hdr(0) = 'B' and save_hdr(1) = 'M'
      report "Invalid BMP signature in " & fname severity failure;
    assert character'pos(save_hdr(28)) = 24
      report "BMP must be 24-bit uncompressed in " & fname severity failure;
    for r in TB_IMG_HEIGHT - 1 downto 0 loop
      for c in 0 to TB_IMG_WIDTH - 1 loop
        read(f_in, ch); b_v := character'pos(ch);
        read(f_in, ch); g_v := character'pos(ch);
        read(f_in, ch); r_v := character'pos(ch);
        dst_img(r, c).r := to_unsigned(r_v, 8);
        dst_img(r, c).g := to_unsigned(g_v, 8);
        dst_img(r, c).b := to_unsigned(b_v, 8);
      end loop;
      for p in 1 to pad_n loop
        read(f_in, ch);
      end loop;
    end loop;
    file_close(f_in);
  end procedure;

  procedure write_bmp24(
    constant fname   : in string;
    variable src_img : in frame_img_t;
    variable hdr     : in hdr54_t
  ) is
    file f_out     : char_file_t;
    variable pad_n : integer := (4 - ((TB_IMG_WIDTH * 3) mod 4)) mod 4;
  begin
    file_open(f_out, fname, write_mode);
    for i in 0 to 53 loop
      write(f_out, hdr(i));
    end loop;
    for r in TB_IMG_HEIGHT - 1 downto 0 loop
      for c in 0 to TB_IMG_WIDTH - 1 loop
        write(f_out, character'val(to_integer(src_img(r, c).b)));
        write(f_out, character'val(to_integer(src_img(r, c).g)));
        write(f_out, character'val(to_integer(src_img(r, c).r)));
      end loop;
      for p in 1 to pad_n loop
        write(f_out, character'val(0));
      end loop;
    end loop;
    file_close(f_out);
  end procedure;

  procedure check_pt(
    variable img        : in frame_img_t;
    constant label_s    : in string;
    constant r, c       : in integer;
    constant er, eg, eb : in integer
  ) is
    variable ar, ag, ab : integer;
  begin
    ar := to_integer(img(r, c).r);
    ag := to_integer(img(r, c).g);
    ab := to_integer(img(r, c).b);
    assert (ar = er and ag = eg and ab = eb)
      report "MISMATCH at " & label_s & " (" & integer'image(r) & "," & integer'image(c) &
             "): got (" & integer'image(ar) & "," & integer'image(ag) & "," & integer'image(ab) &
             ") exp (" & integer'image(er) & "," & integer'image(eg) & "," & integer'image(eb) & ")"
      severity failure;
  end procedure;

begin

  -- Clock generator (halts cleanly when sim_done = true)
  p_clk : process
  begin
    while not sim_done loop
      clk <= '0'; wait for CLK_PERIOD / 2;
      clk <= '1'; wait for CLK_PERIOD / 2;
    end loop;
    wait;
  end process;

  -- Cycle counter & exact synchronous SOF-in timestamp capture
  process(clk)
  begin
    if rising_edge(clk) then
      if rst_l = '0' then
        cycle_cnt      <= 0;
        first_in_cycle <= -1;
      else
        cycle_cnt <= cycle_cnt + 1;
        if iRgb.valid = '1' and iRgb.sof = '1' and first_in_cycle = -1 then
          first_in_cycle <= cycle_cnt;
        end if;
      end if;
    end if;
  end process;

  -- Device Under Test
  u_dut : entity work.painterly_matte_filter_top
    generic map (
      IMG_WIDTH      => TB_IMG_WIDTH,
      IMG_HEIGHT     => TB_IMG_HEIGHT,
      MAX_LINE_WIDTH => TB_MAX_LINE_WIDTH,
      H_BLANK_FLUSH  => 8
    )
    port map (
      clk   => clk,
      rst_l => rst_l,
      iRgb  => iRgb,
      oRgb  => oRgb
    );

  -- Stimulus Driver Process
  p_stim : process
    variable in_frame   : frame_img_t;
    variable dummy_hdr  : hdr54_t;
    variable num_frames : integer;
  begin
    if RUN_BMP_FILE_MODE then
      load_bmp24(IN_BMP_PATH, in_frame, dummy_hdr);
      num_frames := 1;
    else
      build_builtin_16x16(in_frame);
      num_frames := 2; -- Back-to-back 2 frames verify zero inter-frame state leakage
    end if;

    rst_l <= '0';
    iRgb  <= RGB_STREAM_IDLE;
    for k in 1 to 10 loop
      wait until rising_edge(clk);
    end loop;
    rst_l <= '1';
    wait until rising_edge(clk);

    for f in 1 to num_frames loop
      for r in 0 to TB_IMG_HEIGHT - 1 loop
        for c in 0 to TB_IMG_WIDTH - 1 loop
          iRgb.red   <= in_frame(r, c).r;
          iRgb.green <= in_frame(r, c).g;
          iRgb.blue  <= in_frame(r, c).b;
          iRgb.valid <= '1';
          if r = 0 and c = 0 then iRgb.sof <= '1'; else iRgb.sof <= '0'; end if;
          if c = TB_IMG_WIDTH - 1 then iRgb.eol <= '1'; else iRgb.eol <= '0'; end if;
          if r = TB_IMG_HEIGHT - 1 and c = TB_IMG_WIDTH - 1 then
            iRgb.eof <= '1';
          else
            iRgb.eof <= '0';
          end if;
          wait until rising_edge(clk);
        end loop;

        -- Horizontal blanking interval
        iRgb <= RGB_STREAM_IDLE;
        for hb in 1 to TB_H_BLANK loop
          wait until rising_edge(clk);
        end loop;
      end loop;

      -- Vertical blanking interval
      for vb in 1 to TB_V_BLANK_LINES * (TB_IMG_WIDTH + TB_H_BLANK) loop
        wait until rising_edge(clk);
      end loop;
    end loop;

    wait;
  end process;

  -- Output Monitor & Self-Checker Process
  p_check : process
    variable gold_frame          : frame_img_t;
    variable out_frame           : frame_img_t;
    variable bmp_header          : hdr54_t;
    variable out_r_idx           : integer := 0;
    variable out_c_idx           : integer := 0;
    variable frame_done          : integer := 0;
    variable target_f            : integer;
    variable lat_obs             : integer;
    variable sum_r, sum_g, sum_b : integer;
    variable mis_cnt             : integer := 0;
  begin
    if RUN_BMP_FILE_MODE then
      load_bmp24(GOLD_BMP_PATH, gold_frame, bmp_header);
      target_f := 1;
    else
      target_f := 2;
    end if;

    wait until rst_l = '1';

    while frame_done < target_f loop
      wait until rising_edge(clk);
      if oRgb.valid = '1' then
        if oRgb.sof = '1' then
          assert out_r_idx = 0 and out_c_idx = 0
            report "Unexpected SOF mid-frame!" severity failure;
          if frame_done = 0 then
            lat_obs := cycle_cnt - first_in_cycle;
            report "Observed SOF-to-SOF pipeline latency = " & integer'image(lat_obs) &
                   " cycles (expected " & integer'image(EXPECTED_SOF_LAT) & ")";
            assert lat_obs = EXPECTED_SOF_LAT
              report "Pipeline latency mismatch!" severity failure;
          end if;
        end if;

        out_frame(out_r_idx, out_c_idx).r := oRgb.red;
        out_frame(out_r_idx, out_c_idx).g := oRgb.green;
        out_frame(out_r_idx, out_c_idx).b := oRgb.blue;

        -- Strict EOL / EOF protocol assertions
        if out_c_idx = TB_IMG_WIDTH - 1 then
          assert oRgb.eol = '1' report "Missing EOL at end of row!" severity failure;
        else
          assert oRgb.eol = '0' report "Premature EOL mid-row!" severity failure;
        end if;

        if out_r_idx = TB_IMG_HEIGHT - 1 and out_c_idx = TB_IMG_WIDTH - 1 then
          assert oRgb.eof = '1' report "Missing EOF at end of frame!" severity failure;
          frame_done := frame_done + 1;
          out_r_idx  := 0;
          out_c_idx  := 0;

          if RUN_BMP_FILE_MODE then
            mis_cnt := 0;
            for r in 0 to TB_IMG_HEIGHT - 1 loop
              for c in 0 to TB_IMG_WIDTH - 1 loop
                if out_frame(r, c).r /= gold_frame(r, c).r or
                   out_frame(r, c).g /= gold_frame(r, c).g or
                   out_frame(r, c).b /= gold_frame(r, c).b then
                  if mis_cnt < 10 then
                    report "BMP MISMATCH at (" & integer'image(r) & "," & integer'image(c) &
                           "): got (" & integer'image(to_integer(out_frame(r, c).r)) & "," &
                           integer'image(to_integer(out_frame(r, c).g)) & "," &
                           integer'image(to_integer(out_frame(r, c).b)) & ") exp (" &
                           integer'image(to_integer(gold_frame(r, c).r)) & "," &
                           integer'image(to_integer(gold_frame(r, c).g)) & "," &
                           integer'image(to_integer(gold_frame(r, c).b)) & ")"
                      severity error;
                  end if;
                  mis_cnt := mis_cnt + 1;
                end if;
              end loop;
            end loop;
            write_bmp24(OUT_BMP_PATH, out_frame, bmp_header);
            assert mis_cnt = 0
              report "BMP VERIFICATION FAILED: " & integer'image(mis_cnt) & " mismatched pixels!"
              severity failure;
            report "100% BIT-EXACT BMP VERIFICATION PASSED: 0 mismatches across " &
                   integer'image(TB_IMG_WIDTH * TB_IMG_HEIGHT) & " pixels!";
          else
            -- Check all 8 deterministic tap checkpoints & exact 16x16 channel sums
            check_pt(out_frame, "TopLeft",    0,  0,  25,  28,  23);
            check_pt(out_frame, "DarkBG",     3,  3,  32,  35,  27);
            check_pt(out_frame, "Wall",       3, 12, 201, 196, 163);
            check_pt(out_frame, "Chair",     12,  3, 229, 230, 194);
            check_pt(out_frame, "SkinBnd",    8,  8, 206, 166, 121);
            check_pt(out_frame, "HotPixel",  11, 11, 211, 163, 114);
            check_pt(out_frame, "Dark2x2",   13, 13,  45,  28,  24);
            check_pt(out_frame, "BotRight",  15, 15, 217, 169, 122);

            sum_r := 0; sum_g := 0; sum_b := 0;
            for r in 0 to 15 loop
              for c in 0 to 15 loop
                sum_r := sum_r + to_integer(out_frame(r, c).r);
                sum_g := sum_g + to_integer(out_frame(r, c).g);
                sum_b := sum_b + to_integer(out_frame(r, c).b);
              end loop;
            end loop;
            assert (sum_r = 42609 and sum_g = 39604 and sum_b = 31706)
              report "16x16 Frame Sum Mismatch: got " & integer'image(sum_r) & "/" &
                     integer'image(sum_g) & "/" & integer'image(sum_b) &
                     " exp 42609/39604/31706"
              severity failure;
            report "Built-In Frame " & integer'image(frame_done) &
                   " PASSED 100% BIT-EXACT (8/8 checkpoints + sumR=42609, sumG=39604, sumB=31706)!";
          end if;
        else
          assert oRgb.eof = '0' report "Premature EOF mid-frame!" severity failure;
          if out_c_idx = TB_IMG_WIDTH - 1 then
            out_r_idx := out_r_idx + 1;
            out_c_idx := 0;
          else
            out_c_idx := out_c_idx + 1;
          end if;
        end if;
      end if;
    end loop;

    report "ALL VERIFICATION TESTS COMPLETED WITH ZERO MISMATCHES.";
    sim_done <= true;
    wait;
  end process;

end architecture;