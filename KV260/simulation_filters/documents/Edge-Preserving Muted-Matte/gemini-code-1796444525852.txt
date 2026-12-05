--------------------------------------------------------------------------------
-- File        : stage1_cross_median_3x3.vhd
-- Description : Stage 1 Luminance-Ordered 5-Tap Cross-Median Pre-Filter.
--               Eliminates isolated 1-pixel IMX477 hot/dead impulses with zero
--               false colors and zero DSP slices.
-- Latency     : (IMG_WIDTH + H_BLANK) + 7 clock cycles (3 win + 4 core).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.painterly_matte_pkg.all;

entity stage1_cross_median_3x3 is
  generic (
    IMG_WIDTH      : positive := 2048;
    IMG_HEIGHT     : positive := 1152;
    MAX_LINE_WIDTH : positive := 2048;
    H_BLANK_FLUSH  : positive := 8
  );
  port (
    clk   : in  std_logic;
    rst_l : in  std_logic;
    i_rgb : in  rgb_stream_t;
    o_rgb : out rgb_stream_t
  );
end entity;

architecture rtl of stage1_cross_median_3x3 is

  type y5_arr_t is array (0 to 4) of u8_t;

  signal w_valid : std_logic;
  signal w_sof   : std_logic;
  signal w_eol   : std_logic;
  signal w_eof   : std_logic;
  signal w_win   : rgb24_array_t(0 to 8);

  -- 4-stage sorting network pipeline registers
  signal p1_y, p2_y, p3_y       : y5_arr_t := (others => (others => '0'));
  signal p1_px, p2_px, p3_px    : rgb24_5_t := (others => RGB24_ZERO);
  signal p1_v, p2_v, p3_v       : std_logic := '0';
  signal p1_sof, p2_sof, p3_sof : std_logic := '0';
  signal p1_eol, p2_eol, p3_eol : std_logic := '0';
  signal p1_eof, p2_eof, p3_eof : std_logic := '0';
  signal out_r                  : rgb_stream_t := RGB_STREAM_IDLE;

  procedure cswap(
    variable y_arr  : inout y5_arr_t;
    variable px_arr : inout rgb24_5_t;
    constant i      : in integer;
    constant j      : in integer
  ) is
    variable ty  : u8_t;
    variable tpx : rgb24_t;
  begin
    if y_arr(i) > y_arr(j) then
      ty        := y_arr(i);
      y_arr(i)  := y_arr(j);
      y_arr(j)  := ty;
      tpx       := px_arr(i);
      px_arr(i) := px_arr(j);
      px_arr(j) := tpx;
    end if;
  end procedure;

  function luma_key(px : rgb24_t) return u8_t is
    variable acc : unsigned(9 downto 0);
  begin
    acc := resize(px.r, 10) + shift_left(resize(px.g, 10), 1) + resize(px.b, 10);
    return acc(9 downto 2);
  end function;

begin

  u_wgen3 : entity work.window_gen_nxn
    generic map (
      IMG_WIDTH      => IMG_WIDTH,
      IMG_HEIGHT     => IMG_HEIGHT,
      MAX_LINE_WIDTH => MAX_LINE_WIDTH,
      RADIUS         => 1,
      H_BLANK_FLUSH  => H_BLANK_FLUSH
    )
    port map (
      clk     => clk,
      rst_l   => rst_l,
      i_rgb   => i_rgb,
      o_valid => w_valid,
      o_sof   => w_sof,
      o_eol   => w_eol,
      o_eof   => w_eof,
      o_win   => w_win
    );

  process(clk)
    variable vy1, vy2, vy3, vy4     : y5_arr_t;
    variable vpx1, vpx2, vpx3, vpx4 : rgb24_5_t;
  begin
    if rising_edge(clk) then
      if rst_l = '0' then
        p1_v  <= '0'; p1_sof <= '0'; p1_eol <= '0'; p1_eof <= '0';
        p2_v  <= '0'; p2_sof <= '0'; p2_eol <= '0'; p2_eof <= '0';
        p3_v  <= '0'; p3_sof <= '0'; p3_eol <= '0'; p3_eof <= '0';
        out_r <= RGB_STREAM_IDLE;
      else
        -- Core Cycle 1: Extract 5 cross taps (C, N, S, W, E), keys, pairs (0,1),(2,3)
        vpx1(0) := w_win(4); -- Center (1,1)
        vpx1(1) := w_win(1); -- North  (0,1)
        vpx1(2) := w_win(7); -- South  (2,1)
        vpx1(3) := w_win(3); -- West   (1,0)
        vpx1(4) := w_win(5); -- East   (1,2)
        for k in 0 to 4 loop
          vy1(k) := luma_key(vpx1(k));
        end loop;
        cswap(vy1, vpx1, 0, 1);
        cswap(vy1, vpx1, 2, 3);
        p1_y <= vy1; p1_px <= vpx1;
        p1_v <= w_valid; p1_sof <= w_sof; p1_eol <= w_eol; p1_eof <= w_eof;

        -- Core Cycle 2: Pairs (0,2),(1,3) then (0,4)
        vy2 := p1_y; vpx2 := p1_px;
        cswap(vy2, vpx2, 0, 2);
        cswap(vy2, vpx2, 1, 3);
        cswap(vy2, vpx2, 0, 4);
        p2_y <= vy2; p2_px <= vpx2;
        p2_v <= p1_v; p2_sof <= p1_sof; p2_eol <= p1_eol; p2_eof <= p1_eof;

        -- Core Cycle 3: Pair (1,4) then (1,2),(3,4)
        vy3 := p2_y; vpx3 := p2_px;
        cswap(vy3, vpx3, 1, 4);
        cswap(vy3, vpx3, 1, 2);
        cswap(vy3, vpx3, 3, 4);
        p3_y <= vy3; p3_px <= vpx3;
        p3_v <= p2_v; p3_sof <= p2_sof; p3_eol <= p2_eol; p3_eof <= p2_eof;

        -- Core Cycle 4: Final pair (2,3) -> output exact median index 2
        vy4 := p3_y; vpx4 := p3_px;
        cswap(vy4, vpx4, 2, 3);
        out_r.red   <= vpx4(2).r;
        out_r.green <= vpx4(2).g;
        out_r.blue  <= vpx4(2).b;
        out_r.valid <= p3_v;
        out_r.sof   <= p3_sof;
        out_r.eol   <= p3_eol;
        out_r.eof   <= p3_eof;
      end if;
    end if;
  end process;

  o_rgb <= out_r;

end architecture;