--------------------------------------------------------------------------------
-- File        : stage3_joint_bilateral_5x5.vhd
-- Description : Complete streaming 5x5 Joint-L_inf bilateral pass combining
--               window_gen_nxn (R=2) and joint_bilateral_5x5_core.
-- Latency     : 2 * (IMG_WIDTH + H_BLANK) + 15 clock cycles (4 win + 11 core).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use work.painterly_matte_pkg.all;

entity stage3_joint_bilateral_5x5 is
  generic (
    IMG_WIDTH      : positive := 2048;
    IMG_HEIGHT     : positive := 1152;
    MAX_LINE_WIDTH : positive := 2048;
    PASS_ID        : positive := 1;
    H_BLANK_FLUSH  : positive := 8
  );
  port (
    clk   : in  std_logic;
    rst_l : in  std_logic;
    i_rgb : in  rgb_stream_t;
    o_rgb : out rgb_stream_t
  );
end entity;

architecture rtl of stage3_joint_bilateral_5x5 is
  signal w_valid : std_logic;
  signal w_sof   : std_logic;
  signal w_eol   : std_logic;
  signal w_eof   : std_logic;
  signal w_win   : rgb24_array_t(0 to 24);
begin

  u_wgen5 : entity work.window_gen_nxn
    generic map (
      IMG_WIDTH      => IMG_WIDTH,
      IMG_HEIGHT     => IMG_HEIGHT,
      MAX_LINE_WIDTH => MAX_LINE_WIDTH,
      RADIUS         => 2,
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

  u_core : entity work.joint_bilateral_5x5_core
    generic map (
      PASS_ID => PASS_ID
    )
    port map (
      clk     => clk,
      rst_l   => rst_l,
      i_valid => w_valid,
      i_sof   => w_sof,
      i_eol   => w_eol,
      i_eof   => w_eof,
      i_win   => w_win,
      o_rgb   => o_rgb
    );

end architecture;