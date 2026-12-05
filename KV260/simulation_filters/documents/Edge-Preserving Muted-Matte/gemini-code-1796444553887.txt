--------------------------------------------------------------------------------
-- File        : painterly_matte_filter_top.vhd
-- Description : Top-level synthesizable Edge-Preserving Muted-Matte Painterly
--               Filter for AMD Kria KV260 (XCK26-SFVC784-2LV-C) VFP pipeline.
--               Cascades Stage 1 -> Stage 2 -> Stage 3 (3x 5x5 Joint-L_inf BF)
--               -> Stage 4 (BT.709 Matte & Chroma Restraint).
-- Throughput  : 1 pixel/clock steady-state (1080p60, 2048x1152p60, 4K30 UHD).
-- Exact Lat.  : 7 * (IMG_WIDTH + H_BLANK) + 61 clock cycles (SOF to SOF).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use work.painterly_matte_pkg.all;

entity painterly_matte_filter_top is
  generic (
    IMG_WIDTH      : positive     := 2048;
    IMG_HEIGHT     : positive     := 1152;
    MAX_LINE_WIDTH : positive     := 2048;
    H_BLANK_FLUSH  : positive     := 8;
    B_OFF          : offset_3_t   := DEFAULT_B_OFF;
    M_CCM          : ccm_3x3_t    := DEFAULT_M_CCM;
    T_EXP_INT      : int_lut256_t := T_EXP_LUT_INT;
    T_MATTE_INT    : int_lut256_t := T_MATTE_LUT_INT;
    S_CHROMA_INT   : int_lut256_t := S_CHROMA_LUT_INT
  );
  port (
    clk   : in  std_logic;
    rst_l : in  std_logic;
    iRgb  : in  rgb_stream_t;
    oRgb  : out rgb_stream_t
  );
end entity;

architecture rtl of painterly_matte_filter_top is
  signal s1_rgb  : rgb_stream_t;
  signal s2_rgb  : rgb_stream_t;
  signal s3a_rgb : rgb_stream_t;
  signal s3b_rgb : rgb_stream_t;
  signal s3c_rgb : rgb_stream_t;
begin

  -- Stage 1: 3x3 Luminance-Ordered 5-Tap Cross-Median Pre-Filter
  u_stage1 : entity work.stage1_cross_median_3x3
    generic map (
      IMG_WIDTH      => IMG_WIDTH,
      IMG_HEIGHT     => IMG_HEIGHT,
      MAX_LINE_WIDTH => MAX_LINE_WIDTH,
      H_BLANK_FLUSH  => H_BLANK_FLUSH
    )
    port map (
      clk   => clk,
      rst_l => rst_l,
      i_rgb => iRgb,
      o_rgb => s1_rgb
    );

  -- Stage 2: IMX477 Black-Pedestal + Q3.10 3x3 CCM + Monotonic Exposure LUT
  u_stage2 : entity work.stage2_wb_ccm_tone
    generic map (
      B_OFF     => B_OFF,
      M_CCM     => M_CCM,
      T_EXP_INT => T_EXP_INT
    )
    port map (
      clk   => clk,
      rst_l => rst_l,
      i_rgb => s1_rgb,
      o_rgb => s2_rgb
    );

  -- Stage 3a: 5x5 Joint-L_inf Bilateral Pass 1 (sigma_r = 32.0)
  u_stage3a : entity work.stage3_joint_bilateral_5x5
    generic map (
      IMG_WIDTH      => IMG_WIDTH,
      IMG_HEIGHT     => IMG_HEIGHT,
      MAX_LINE_WIDTH => MAX_LINE_WIDTH,
      PASS_ID        => 1,
      H_BLANK_FLUSH  => H_BLANK_FLUSH
    )
    port map (
      clk   => clk,
      rst_l => rst_l,
      i_rgb => s2_rgb,
      o_rgb => s3a_rgb
    );

  -- Stage 3b: 5x5 Joint-L_inf Bilateral Pass 2 (sigma_r = 26.0)
  u_stage3b : entity work.stage3_joint_bilateral_5x5
    generic map (
      IMG_WIDTH      => IMG_WIDTH,
      IMG_HEIGHT     => IMG_HEIGHT,
      MAX_LINE_WIDTH => MAX_LINE_WIDTH,
      PASS_ID        => 2,
      H_BLANK_FLUSH  => H_BLANK_FLUSH
    )
    port map (
      clk   => clk,
      rst_l => rst_l,
      i_rgb => s3a_rgb,
      o_rgb => s3b_rgb
    );

  -- Stage 3c: 5x5 Joint-L_inf Bilateral Pass 3 (sigma_r = 22.0)
  u_stage3c : entity work.stage3_joint_bilateral_5x5
    generic map (
      IMG_WIDTH      => IMG_WIDTH,
      IMG_HEIGHT     => IMG_HEIGHT,
      MAX_LINE_WIDTH => MAX_LINE_WIDTH,
      PASS_ID        => 3,
      H_BLANK_FLUSH  => H_BLANK_FLUSH
    )
    port map (
      clk   => clk,
      rst_l => rst_l,
      i_rgb => s3b_rgb,
      o_rgb => s3c_rgb
    );

  -- Stage 4: Full-Range BT.709 YCbCr Muted-Matte Tone & Chroma Restraint
  u_stage4 : entity work.stage4_matte_ycbcr_grade
    generic map (
      T_MATTE_INT  => T_MATTE_INT,
      S_CHROMA_INT => S_CHROMA_INT
    )
    port map (
      clk   => clk,
      rst_l => rst_l,
      i_rgb => s3c_rgb,
      o_rgb => oRgb
    );

end architecture;