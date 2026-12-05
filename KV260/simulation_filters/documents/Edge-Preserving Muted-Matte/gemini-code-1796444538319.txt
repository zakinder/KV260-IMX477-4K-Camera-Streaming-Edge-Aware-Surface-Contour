--------------------------------------------------------------------------------
-- File        : joint_bilateral_5x5_core.vhd
-- Description : 11-cycle fully pipelined 5x5 Joint-L_inf bilateral filter core.
--               - 25 parallel L_inf distances & Wr_LUT lookups
--               - Zero-DSP shift-add Ws * Wr weight computation
--               - 75x DSP48E2 weighted pixel products + 5-level binary adder trees
--               - Division-free 4096x18 BRAM RECIP_LUT + 3x DSP48E2 normalization
-- Latency     : Exactly 11 clock cycles.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.painterly_matte_pkg.all;

entity joint_bilateral_5x5_core is
  generic (
    PASS_ID : positive := 1  -- 1: sigma_r=32, 2: sigma_r=26, 3: sigma_r=22
  );
  port (
    clk     : in  std_logic;
    rst_l   : in  std_logic;
    i_valid : in  std_logic;
    i_sof   : in  std_logic;
    i_eol   : in  std_logic;
    i_eof   : in  std_logic;
    i_win   : in  rgb24_array_t(0 to 24);
    o_rgb   : out rgb_stream_t
  );
end entity;

architecture rtl of joint_bilateral_5x5_core is

  constant WR_ROM : u6_lut256_t := select_wr_lut(PASS_ID);

  type u8_25_t  is array (0 to 24) of u8_t;
  type u6_25_t  is array (0 to 24) of u6_t;
  type u9_25_t  is array (0 to 24) of u9_t;
  type u17_25_t is array (0 to 24) of unsigned(16 downto 0);

  type u10_13_t is array (0 to 12) of unsigned(9 downto 0);
  type u18_13_t is array (0 to 12) of unsigned(17 downto 0);
  type u11_7_t  is array (0 to 6)  of unsigned(10 downto 0);
  type u19_7_t  is array (0 to 6)  of unsigned(18 downto 0);
  type u12_4_t  is array (0 to 3)  of unsigned(11 downto 0);
  type u20_4_t  is array (0 to 3)  of unsigned(19 downto 0);
  type u12_2_t  is array (0 to 1)  of unsigned(11 downto 0);
  type u20_2_t  is array (0 to 1)  of unsigned(19 downto 0);

  -- Pipeline control shift registers (stages 1 to 10)
  signal v_p, sof_p, eol_p, eof_p : std_logic_vector(1 to 10) := (others => '0');

  -- Stage 1: L_inf distances + aligned pixels
  signal s1_dinf : u8_25_t := (others => (others => '0'));
  signal s1_px   : rgb24_array_t(0 to 24) := (others => RGB24_ZERO);

  -- Stage 2: Range weights + aligned pixels
  signal s2_wr : u6_25_t := (others => (others => '0'));
  signal s2_px : rgb24_array_t(0 to 24) := (others => RGB24_ZERO);

  -- Stage 3: Combined tap weights (9u) + weighted RGB products (17u)
  signal s3_w  : u9_25_t  := (others => (others => '0'));
  signal s3_r  : u17_25_t := (others => (others => '0'));
  signal s3_g  : u17_25_t := (others => (others => '0'));
  signal s3_b  : u17_25_t := (others => (others => '0'));
  attribute use_dsp : string;
  attribute use_dsp of s3_r : signal is "yes";
  attribute use_dsp of s3_g : signal is "yes";
  attribute use_dsp of s3_b : signal is "yes";

  -- Stages 4..8: 5-level balanced pipelined binary adder trees (25->13->7->4->2->1)
  signal s4_w : u10_13_t := (others => (others => '0'));
  signal s4_r, s4_g, s4_b : u18_13_t := (others => (others => '0'));

  signal s5_w : u11_7_t := (others => (others => '0'));
  signal s5_r, s5_g, s5_b : u19_7_t := (others => (others => '0'));

  signal s6_w : u12_4_t := (others => (others => '0'));
  signal s6_r, s6_g, s6_b : u20_4_t := (others => (others => '0'));

  signal s7_w : u12_2_t := (others => (others => '0'));
  signal s7_r, s7_g, s7_b : u20_2_t := (others => (others => '0'));

  signal s8_wsum : unsigned(11 downto 0) := (others => '0');
  signal s8_rsum, s8_gsum, s8_bsum : unsigned(19 downto 0) := (others => '0');

  -- Stage 9: RECIP_LUT 1-cycle BRAM output + aligned channel sums
  signal s9_recip : unsigned(17 downto 0);
  signal s9_rsum, s9_gsum, s9_bsum : unsigned(19 downto 0) := (others => '0');

  -- Stage 10: DSP48E2 normalization products (20u x 18u = 38u, MREG)
  signal s10_rp, s10_gp, s10_bp : unsigned(37 downto 0) := (others => '0');
  attribute use_dsp of s10_rp : signal is "yes";
  attribute use_dsp of s10_gp : signal is "yes";
  attribute use_dsp of s10_bp : signal is "yes";

  -- Stage 11: Final rounded + saturated 8-bit outputs (PREG)
  signal out_r : rgb_stream_t := RGB_STREAM_IDLE;

begin

  -- Dedicated UG901 BRAM Reciprocal ROM (1-cycle latency from s8_wsum to s9_recip)
  u_recip_rom : entity work.recip_lut_rom
    port map (
      clk    => clk,
      i_addr => s8_wsum,
      o_data => s9_recip
    );

  process(clk)
    variable ctr                 : rgb24_t;
    variable dr, dg, db          : u8_t;
    variable wt_v                : u9_t;
    variable r_rnd, g_rnd, b_rnd : unsigned(37 downto 0);
  begin
    if rising_edge(clk) then
      if rst_l = '0' then
        v_p     <= (others => '0');
        sof_p   <= (others => '0');
        eol_p   <= (others => '0');
        eof_p   <= (others => '0');
        s8_wsum <= (others => '0');
        out_r   <= RGB_STREAM_IDLE;
      else
        -- Control strobe pipeline (Stages 1..10)
        v_p(1)   <= i_valid;
        sof_p(1) <= i_sof;
        eol_p(1) <= i_eol;
        eof_p(1) <= i_eof;
        for st in 2 to 10 loop
          v_p(st)   <= v_p(st - 1);
          sof_p(st) <= sof_p(st - 1);
          eol_p(st) <= eol_p(st - 1);
          eof_p(st) <= eof_p(st - 1);
        end loop;

        -- Stage 1: 25 parallel Joint-L_inf color distances against center idx 12
        ctr := i_win(12);
        for k in 0 to 24 loop
          dr := abs_diff8(i_win(k).r, ctr.r);
          dg := abs_diff8(i_win(k).g, ctr.g);
          db := abs_diff8(i_win(k).b, ctr.b);
          s1_dinf(k) <= max3_u8(dr, dg, db);
          s1_px(k)   <= i_win(k);
        end loop;

        -- Stage 2: 25 parallel Wr_LUT lookups
        for k in 0 to 24 loop
          s2_wr(k) <= WR_ROM(to_integer(s1_dinf(k)));
          s2_px(k) <= s1_px(k);
        end loop;

        -- Stage 3: DSP-free Ws*Wr shift-add + 75 parallel W*C multiplications
        for k in 0 to 24 loop
          wt_v    := mul_ws_const(WS_5X5_FLAT(k), s2_wr(k));
          s3_w(k) <= wt_v;
          s3_r(k) <= wt_v * s2_px(k).r;
          s3_g(k) <= wt_v * s2_px(k).g;
          s3_b(k) <= wt_v * s2_px(k).b;
        end loop;

        -- Stage 4: Adder tree Level 1 (25 -> 13)
        for k in 0 to 11 loop
          s4_w(k) <= resize(s3_w(2 * k), 10) + resize(s3_w(2 * k + 1), 10);
          s4_r(k) <= resize(s3_r(2 * k), 18) + resize(s3_r(2 * k + 1), 18);
          s4_g(k) <= resize(s3_g(2 * k), 18) + resize(s3_g(2 * k + 1), 18);
          s4_b(k) <= resize(s3_b(2 * k), 18) + resize(s3_b(2 * k + 1), 18);
        end loop;
        s4_w(12) <= resize(s3_w(24), 10);
        s4_r(12) <= resize(s3_r(24), 18);
        s4_g(12) <= resize(s3_g(24), 18);
        s4_b(12) <= resize(s3_b(24), 18);

        -- Stage 5: Adder tree Level 2 (13 -> 7)
        for k in 0 to 5 loop
          s5_w(k) <= resize(s4_w(2 * k), 11) + resize(s4_w(2 * k + 1), 11);
          s5_r(k) <= resize(s4_r(2 * k), 19) + resize(s4_r(2 * k + 1), 19);
          s5_g(k) <= resize(s4_g(2 * k), 19) + resize(s4_g(2 * k + 1), 19);
          s5_b(k) <= resize(s4_b(2 * k), 19) + resize(s4_b(2 * k + 1), 19);
        end loop;
        s5_w(6) <= resize(s4_w(12), 11);
        s5_r(6) <= resize(s4_r(12), 19);
        s5_g(6) <= resize(s4_g(12), 19);
        s5_b(6) <= resize(s4_b(12), 19);

        -- Stage 6: Adder tree Level 3 (7 -> 4)
        for k in 0 to 2 loop
          s6_w(k) <= resize(s5_w(2 * k), 12) + resize(s5_w(2 * k + 1), 12);
          s6_r(k) <= resize(s5_r(2 * k), 20) + resize(s5_r(2 * k + 1), 20);
          s6_g(k) <= resize(s5_g(2 * k), 20) + resize(s5_g(2 * k + 1), 20);
          s6_b(k) <= resize(s5_b(2 * k), 20) + resize(s5_b(2 * k + 1), 20);
        end loop;
        s6_w(3) <= resize(s5_w(6), 12);
        s6_r(3) <= resize(s5_r(6), 20);
        s6_g(3) <= resize(s5_g(6), 20);
        s6_b(3) <= resize(s5_b(6), 20);

        -- Stage 7: Adder tree Level 4 (4 -> 2)
        for k in 0 to 1 loop
          s7_w(k) <= s6_w(2 * k) + s6_w(2 * k + 1);
          s7_r(k) <= s6_r(2 * k) + s6_r(2 * k + 1);
          s7_g(k) <= s6_g(2 * k) + s6_g(2 * k + 1);
          s7_b(k) <= s6_b(2 * k) + s6_b(2 * k + 1);
        end loop;

        -- Stage 8: Adder tree Level 5 (2 -> 1) -> drives u_recip_rom address
        s8_wsum <= s7_w(0) + s7_w(1);
        s8_rsum <= s7_r(0) + s7_r(1);
        s8_gsum <= s7_g(0) + s7_g(1);
        s8_bsum <= s7_b(0) + s7_b(1);

        -- Stage 9: Align R/G/B sums with 1-cycle BRAM RECIP_LUT output
        s9_rsum <= s8_rsum;
        s9_gsum <= s8_gsum;
        s9_bsum <= s8_bsum;

        -- Stage 10: DSP48E2 normalization multiply (20u x 18u = 38u)
        s10_rp <= s9_rsum * s9_recip;
        s10_gp <= s9_gsum * s9_recip;
        s10_bp <= s9_bsum * s9_recip;

        -- Stage 11: Half-LSB round (+2^23 = 8388608), >> 24, clamp [0..255]
        r_rnd := s10_rp + to_unsigned(8388608, 38);
        g_rnd := s10_gp + to_unsigned(8388608, 38);
        b_rnd := s10_bp + to_unsigned(8388608, 38);

        out_r.red   <= clip8_unsigned(r_rnd(37 downto 24));
        out_r.green <= clip8_unsigned(g_rnd(37 downto 24));
        out_r.blue  <= clip8_unsigned(b_rnd(37 downto 24));
        out_r.valid <= v_p(10);
        out_r.sof   <= sof_p(10);
        out_r.eol   <= eol_p(10);
        out_r.eof   <= eof_p(10);
      end if;
    end if;
  end process;

  o_rgb <= out_r;

end architecture;