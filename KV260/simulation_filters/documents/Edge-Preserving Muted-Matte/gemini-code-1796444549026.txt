--------------------------------------------------------------------------------
-- File        : stage4_matte_ycbcr_grade.vhd
-- Description : Stage 4 Full-Range ITU-R BT.709 RGB->YCbCr -> Matte Luminance
--               LUT [20..242] + Shadow-Safe Chroma Scale (Q1.8) -> YCbCr->RGB.
--               Preserves exact 256/256 zero-drift gray axis.
-- Latency     : Exactly 5 clock cycles.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.painterly_matte_pkg.all;

entity stage4_matte_ycbcr_grade is
  generic (
    T_MATTE_INT  : int_lut256_t := T_MATTE_LUT_INT;
    S_CHROMA_INT : int_lut256_t := S_CHROMA_LUT_INT
  );
  port (
    clk   : in  std_logic;
    rst_l : in  std_logic;
    i_rgb : in  rgb_stream_t;
    o_rgb : out rgb_stream_t
  );
end entity;

architecture rtl of stage4_matte_ycbcr_grade is

  signal t_matte_rom  : u8_lut256_t := to_u8_lut(T_MATTE_INT);
  signal s_chroma_rom : u9_lut256_t := to_u9_lut(S_CHROMA_INT);
  attribute rom_style : string;
  attribute rom_style of t_matte_rom  : signal is "distributed";
  attribute rom_style of s_chroma_rom : signal is "distributed";

  -- Cycle 1: Forward BT.709 accumulators
  signal s1_y_acc  : unsigned(17 downto 0) := (others => '0');
  signal s1_cb_acc : signed(19 downto 0)   := (others => '0');
  signal s1_cr_acc : signed(19 downto 0)   := (others => '0');
  signal s1_v, s1_sof, s1_eol, s1_eof : std_logic := '0';

  -- Cycle 2: Rounded Y [0..255], Cb [-127..128], Cr [-127..128]
  signal s2_y  : u8_t              := (others => '0');
  signal s2_cb : signed(9 downto 0) := (others => '0');
  signal s2_cr : signed(9 downto 0) := (others => '0');
  signal s2_v, s2_sof, s2_eol, s2_eof : std_logic := '0';

  -- Cycle 3: ROM outputs + delayed Cb/Cr
  signal s3_yn   : u8_t              := (others => '0');
  signal s3_schr : u9_t              := (others => '0');
  signal s3_cb   : signed(9 downto 0) := (others => '0');
  signal s3_cr   : signed(9 downto 0) := (others => '0');
  signal s3_v, s3_sof, s3_eol, s3_eof : std_logic := '0';

  -- Cycle 4: Scaled signed Cb'/Cr' + delayed Y'
  signal s4_yn  : u8_t              := (others => '0');
  signal s4_cbn : signed(9 downto 0) := (others => '0');
  signal s4_crn : signed(9 downto 0) := (others => '0');
  signal s4_v, s4_sof, s4_eol, s4_eof : std_logic := '0';

  -- Cycle 5: Final RGB output registers
  signal out_r : rgb_stream_t := RGB_STREAM_IDLE;

begin

  process(clk)
    variable r_u, g_u, b_u          : u8_t;
    variable r_s, g_s, b_s          : signed(8 downto 0);
    variable y_sh                   : u8_t;
    variable cb_prod, cr_prod       : signed(19 downto 0);
    variable r_prod, g_prod, b_prod : signed(21 downto 0);
    variable y_s12                  : signed(11 downto 0);
  begin
    if rising_edge(clk) then
      if rst_l = '0' then
        s1_v  <= '0'; s1_sof <= '0'; s1_eol <= '0'; s1_eof <= '0';
        s2_v  <= '0'; s2_sof <= '0'; s2_eol <= '0'; s2_eof <= '0';
        s3_v  <= '0'; s3_sof <= '0'; s3_eol <= '0'; s3_eof <= '0';
        s4_v  <= '0'; s4_sof <= '0'; s4_eol <= '0'; s4_eof <= '0';
        out_r <= RGB_STREAM_IDLE;
      else
        -- Cycle 1: Forward BT.709 Q0.10 MACs (exact zero-sum chroma rows)
        r_u := i_rgb.red;
        g_u := i_rgb.green;
        b_u := i_rgb.blue;
        r_s := signed('0' & r_u);
        g_s := signed('0' & g_u);
        b_s := signed('0' & b_u);

        s1_y_acc <= resize(to_unsigned(218, 10) * r_u, 18)
                  + resize(to_unsigned(732, 10) * g_u, 18)
                  + resize(to_unsigned(74, 10)  * b_u, 18)
                  + to_unsigned(512, 18);

        s1_cb_acc <= (to_signed(-117, 11) * r_s)
                   + (to_signed(-395, 11) * g_s)
                   + shift_left(resize(b_s, 20), 9)
                   + to_signed(512, 20);

        s1_cr_acc <= shift_left(resize(r_s, 20), 9)
                   + (to_signed(-465, 11) * g_s)
                   + (to_signed(-47, 11)  * b_s)
                   + to_signed(512, 20);

        s1_v <= i_rgb.valid; s1_sof <= i_rgb.sof; s1_eol <= i_rgb.eol; s1_eof <= i_rgb.eof;

        -- Cycle 2: Arithmetic right-shift by 10 & clamp Y to [0..255]
        y_sh  := clip8_unsigned(s1_y_acc(17 downto 10));
        s2_y  <= y_sh;
        s2_cb <= resize(shift_right(s1_cb_acc, 10), 10);
        s2_cr <= resize(shift_right(s1_cr_acc, 10), 10);
        s2_v  <= s1_v; s2_sof <= s1_sof; s2_eol <= s1_eol; s2_eof <= s1_eof;

        -- Cycle 3: Synchronous Matte & Chroma-Scale ROM lookup
        s3_yn   <= t_matte_rom(to_integer(s2_y));
        s3_schr <= s_chroma_rom(to_integer(s2_y));
        s3_cb   <= s2_cb;
        s3_cr   <= s2_cr;
        s3_v    <= s2_v; s3_sof <= s2_sof; s3_eol <= s2_eol; s3_eof <= s2_eof;

        -- Cycle 4: Signed Q1.8 chroma scaling with half-LSB rounding (+128) >> 8
        cb_prod := s3_cb * signed('0' & s3_schr) + to_signed(128, 20);
        cr_prod := s3_cr * signed('0' & s3_schr) + to_signed(128, 20);
        s4_yn   <= s3_yn;
        s4_cbn  <= resize(shift_right(cb_prod, 8), 10);
        s4_crn  <= resize(shift_right(cr_prod, 8), 10);
        s4_v    <= s3_v; s4_sof <= s3_sof; s4_eol <= s3_eol; s4_eof <= s3_eof;

        -- Cycle 5: Inverse BT.709 Q2.10 -> RGB + clamp [0..255]
        r_prod := (to_signed(1613, 12) * s4_crn) + to_signed(512, 22);
        g_prod := (to_signed(-192, 12) * s4_cbn)
                + (to_signed(-479, 12) * s4_crn)
                + to_signed(512, 22);
        b_prod := (to_signed(1900, 12) * s4_cbn) + to_signed(512, 22);

        y_s12 := signed(resize(s4_yn, 12));
        out_r.red   <= clip8_signed(y_s12 + resize(shift_right(r_prod, 10), 12));
        out_r.green <= clip8_signed(y_s12 + resize(shift_right(g_prod, 10), 12));
        out_r.blue  <= clip8_signed(y_s12 + resize(shift_right(b_prod, 10), 12));
        out_r.valid <= s4_v;
        out_r.sof   <= s4_sof;
        out_r.eol   <= s4_eol;
        out_r.eof   <= s4_eof;
      end if;
    end if;
  end process;

  o_rgb <= out_r;

end architecture;