library ieee;
use ieee.std_logic_1164.all;

-- RGB10 AXI4-Stream wrapper. The existing Filter 3 pipeline and the grade below
-- use the high eight bits of each component. Output RGB10 has zero low bits.
entity designer10_fusion_axis is
  generic (
    G_WIDTH  : positive := 2048;
    G_HEIGHT : positive := 1152;
    G_SMOOTH_PAIRS : integer range 1 to 2 := 2
  );
  port (
    aclk, aresetn : in std_logic;
    s_axis_tdata  : in std_logic_vector(29 downto 0);
    s_axis_tvalid, s_axis_tuser, s_axis_tlast : in std_logic;
    s_axis_tready : out std_logic;
    m_axis_tdata  : out std_logic_vector(29 downto 0);
    m_axis_tvalid, m_axis_tuser, m_axis_tlast : out std_logic;
    m_axis_tready : in std_logic;
    -- A metering-only frame, selected at SOF, updates Filter 3 exposure.
    s_axis_meter_only : in std_logic := '0';
    -- Observation only. Leave these ports open in the camera integration.
    base_tdata  : out std_logic_vector(23 downto 0);
    base_tvalid, base_tready, base_tuser, base_tlast : out std_logic
  );
end entity;

architecture rtl of designer10_fusion_axis is
  signal input_rgb, surface_rgb, graded_rgb : std_logic_vector(23 downto 0);
  signal base_valid, base_ready, base_sof, base_eol : std_logic;
  signal grade_valid, grade_ready, grade_sof, grade_eol : std_logic;
  signal graded_rgb10, smoothed_rgb10 : std_logic_vector(29 downto 0);
  signal smooth_valid, smooth_ready, smooth_sof, smooth_eol : std_logic;
  signal packed_in, packed_out : std_logic_vector(31 downto 0);
begin
  input_rgb <= s_axis_tdata(29 downto 22) & s_axis_tdata(19 downto 12) &
               s_axis_tdata(9 downto 2);

  filter3 : entity work.designer_filter_axis
    generic map (G_PROFILE => 3, G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT)
    port map (
      aclk => aclk, aresetn => aresetn, s_axis_meter_only => s_axis_meter_only,
      s_axis_tdata => input_rgb, s_axis_tvalid => s_axis_tvalid,
      s_axis_tready => s_axis_tready, s_axis_tuser => s_axis_tuser,
      s_axis_tlast => s_axis_tlast, m_axis_tdata => surface_rgb,
      m_axis_tvalid => base_valid, m_axis_tready => base_ready,
      m_axis_tuser => base_sof, m_axis_tlast => base_eol
    );

  base_tdata <= surface_rgb;
  base_tvalid <= base_valid;
  base_tready <= base_ready;
  base_tuser <= base_sof;
  base_tlast <= base_eol;

  grade : entity work.designer10_grade_axis
    port map (
      aclk => aclk, aresetn => aresetn,
      s_axis_tdata => surface_rgb, s_axis_tvalid => base_valid,
      s_axis_tready => base_ready, s_axis_tuser => base_sof,
      s_axis_tlast => base_eol, m_axis_tdata => graded_rgb,
      m_axis_tvalid => grade_valid, m_axis_tready => grade_ready,
      m_axis_tuser => grade_sof, m_axis_tlast => grade_eol
    );

  graded_rgb10 <= graded_rgb(23 downto 16) & "00" & graded_rgb(15 downto 8) & "00" &
                  graded_rgb(7 downto 0) & "00";
  range_smoother : entity work.rev6_rgb_range_filter
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT, G_PAIRS => G_SMOOTH_PAIRS)
    port map (
      aclk => aclk, aresetn => aresetn,
      s_axis_tdata => graded_rgb10, s_axis_tvalid => grade_valid,
      s_axis_tready => grade_ready, s_axis_tuser => grade_sof,
      s_axis_tlast => grade_eol, m_axis_tdata => smoothed_rgb10,
      m_axis_tvalid => smooth_valid, m_axis_tready => smooth_ready,
      m_axis_tuser => smooth_sof, m_axis_tlast => smooth_eol
    );

  -- Keep the frame/line markers in the same independently stalled register as RGB.
  packed_in <= smooth_sof & smooth_eol & smoothed_rgb10;
  output_slice : entity work.olo_base_pl_stage
    generic map (Width_g => 32, UseReady_g => true, Stages_g => 1)
    port map (
      Clk => aclk, Rst => not aresetn, In_Valid => smooth_valid,
      In_Ready => smooth_ready, In_Data => packed_in,
      Out_Valid => m_axis_tvalid, Out_Ready => m_axis_tready, Out_Data => packed_out
    );

  m_axis_tdata <= packed_out(29 downto 0);
  m_axis_tlast <= packed_out(30);
  m_axis_tuser <= packed_out(31);
end architecture;
