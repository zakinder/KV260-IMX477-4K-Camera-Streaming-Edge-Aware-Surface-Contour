--------------------------------------------------------------------------------
-- File        : stage2_wb_ccm_tone.vhd
-- Description : Stage 2 Radiometric Recovery: per-channel black-level pedestal
--               subtraction, signed Q3.10 3x3 CCM (9x DSP48E2), and monotonic
--               256x8u exposure ROM LUT.
-- Latency     : Exactly 4 clock cycles.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.painterly_matte_pkg.all;

entity stage2_wb_ccm_tone is
  generic (
    B_OFF     : offset_3_t   := DEFAULT_B_OFF;
    M_CCM     : ccm_3x3_t    := DEFAULT_M_CCM;
    T_EXP_INT : int_lut256_t := T_EXP_LUT_INT
  );
  port (
    clk   : in  std_logic;
    rst_l : in  std_logic;
    i_rgb : in  rgb_stream_t;
    o_rgb : out rgb_stream_t
  );
end entity;

architecture rtl of stage2_wb_ccm_tone is

  signal t_exp_rom : u8_lut256_t := to_u8_lut(T_EXP_INT);
  attribute rom_style : string;
  attribute rom_style of t_exp_rom : signal is "distributed";

  -- Stage 1: Black-pedestal subtracted [0..255] in signed(9 downto 0)
  signal s1_r0, s1_g0, s1_b0          : signed(9 downto 0) := (others => '0');
  signal s1_v, s1_sof, s1_eol, s1_eof : std_logic := '0';

  -- Stage 2: 9 DSP48E2 products (13s x 10s = 23s -> stored in 24s)
  signal s2_p00, s2_p01, s2_p02       : signed(23 downto 0) := (others => '0');
  signal s2_p10, s2_p11, s2_p12       : signed(23 downto 0) := (others => '0');
  signal s2_p20, s2_p21, s2_p22       : signed(23 downto 0) := (others => '0');
  signal s2_v, s2_sof, s2_eol, s2_eof : std_logic := '0';

  attribute use_dsp : string;
  attribute use_dsp of s2_p00 : signal is "yes";
  attribute use_dsp of s2_p01 : signal is "yes";
  attribute use_dsp of s2_p02 : signal is "yes";
  attribute use_dsp of s2_p10 : signal is "yes";
  attribute use_dsp of s2_p11 : signal is "yes";
  attribute use_dsp of s2_p12 : signal is "yes";
  attribute use_dsp of s2_p20 : signal is "yes";
  attribute use_dsp of s2_p21 : signal is "yes";
  attribute use_dsp of s2_p22 : signal is "yes";

  -- Stage 3: Rounded + saturated 8-bit pre-LUT RGB
  signal s3_r1, s3_g1, s3_b1          : u8_t := (others => '0');
  signal s3_v, s3_sof, s3_eol, s3_eof : std_logic := '0';

  -- Stage 4: Output registers
  signal out_r : rgb_stream_t := RGB_STREAM_IDLE;

begin

  process(clk)
    variable r_sub, g_sub, b_sub : signed(9 downto 0);
    variable acc_r, acc_g, acc_b : signed(23 downto 0);
  begin
    if rising_edge(clk) then
      if rst_l = '0' then
        s1_v  <= '0'; s1_sof <= '0'; s1_eol <= '0'; s1_eof <= '0';
        s2_v  <= '0'; s2_sof <= '0'; s2_eol <= '0'; s2_eof <= '0';
        s3_v  <= '0'; s3_sof <= '0'; s3_eol <= '0'; s3_eof <= '0';
        out_r <= RGB_STREAM_IDLE;
      else
        -- Cycle 1: Saturating black-level subtraction
        r_sub := signed(resize(i_rgb.red, 10))   - to_signed(B_OFF(0), 10);
        g_sub := signed(resize(i_rgb.green, 10)) - to_signed(B_OFF(1), 10);
        b_sub := signed(resize(i_rgb.blue, 10))  - to_signed(B_OFF(2), 10);
        if r_sub < 0 then s1_r0 <= (others => '0'); else s1_r0 <= r_sub; end if;
        if g_sub < 0 then s1_g0 <= (others => '0'); else s1_g0 <= g_sub; end if;
        if b_sub < 0 then s1_b0 <= (others => '0'); else s1_b0 <= b_sub; end if;
        s1_v <= i_rgb.valid; s1_sof <= i_rgb.sof; s1_eol <= i_rgb.eol; s1_eof <= i_rgb.eof;

        -- Cycle 2: 9 parallel signed Q3.10 DSP48E2 multiplications
        s2_p00 <= resize(to_signed(M_CCM(0, 0), 13) * s1_r0, 24);
        s2_p01 <= resize(to_signed(M_CCM(0, 1), 13) * s1_g0, 24);
        s2_p02 <= resize(to_signed(M_CCM(0, 2), 13) * s1_b0, 24);
        s2_p10 <= resize(to_signed(M_CCM(1, 0), 13) * s1_r0, 24);
        s2_p11 <= resize(to_signed(M_CCM(1, 1), 13) * s1_g0, 24);
        s2_p12 <= resize(to_signed(M_CCM(1, 2), 13) * s1_b0, 24);
        s2_p20 <= resize(to_signed(M_CCM(2, 0), 13) * s1_r0, 24);
        s2_p21 <= resize(to_signed(M_CCM(2, 1), 13) * s1_g0, 24);
        s2_p22 <= resize(to_signed(M_CCM(2, 2), 13) * s1_b0, 24);
        s2_v <= s1_v; s2_sof <= s1_sof; s2_eol <= s1_eol; s2_eof <= s1_eof;

        -- Cycle 3: Row accumulation + half-LSB rounding (+512) + >> 10 + saturate [0..255]
        acc_r := s2_p00 + s2_p01 + s2_p02 + to_signed(512, 24);
        acc_g := s2_p10 + s2_p11 + s2_p12 + to_signed(512, 24);
        acc_b := s2_p20 + s2_p21 + s2_p22 + to_signed(512, 24);
        s3_r1 <= clip8_signed(shift_right(acc_r, 10));
        s3_g1 <= clip8_signed(shift_right(acc_g, 10));
        s3_b1 <= clip8_signed(shift_right(acc_b, 10));
        s3_v  <= s2_v; s3_sof <= s2_sof; s3_eol <= s2_eol; s3_eof <= s2_eof;

        -- Cycle 4: Synchronous Exposure ROM LUT
        out_r.red   <= t_exp_rom(to_integer(s3_r1));
        out_r.green <= t_exp_rom(to_integer(s3_g1));
        out_r.blue  <= t_exp_rom(to_integer(s3_b1));
        out_r.valid <= s3_v;
        out_r.sof   <= s3_sof;
        out_r.eol   <= s3_eol;
        out_r.eof   <= s3_eof;
      end if;
    end if;
  end process;

  o_rgb <= out_r;

end architecture;