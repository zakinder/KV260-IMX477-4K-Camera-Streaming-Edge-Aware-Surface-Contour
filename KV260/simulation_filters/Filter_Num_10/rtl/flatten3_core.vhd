library ieee;
use ieee.std_logic_1164.all;

-- RGB888 processing core. Dimensions are held for the entire frame, including
-- its replicated right and bottom borders, by the outer RGB10 wrapper.
entity flatten3_core is
  generic (G_WIDTH : positive := 3840; G_HEIGHT : positive := 2160);
  port (
    aclk, aresetn               : in  std_logic;
    active_width, active_height : in  std_logic_vector(15 downto 0);
    s_axis_tdata                : in  std_logic_vector(23 downto 0);
    s_axis_tvalid               : in  std_logic;
    s_axis_tready               : out std_logic;
    s_axis_tuser, s_axis_tlast  : in  std_logic;
    m_axis_tdata                : out std_logic_vector(23 downto 0);
    m_axis_tvalid               : out std_logic;
    m_axis_tready               : in  std_logic;
    m_axis_tuser, m_axis_tlast  : out std_logic
  );
end entity;

architecture rtl of flatten3_core is
  type data_bus is array (0 to 2) of std_logic_vector(23 downto 0);
  signal pixels : data_bus;
  signal valid, ready, sof, eol : std_logic_vector(0 to 2);
  type settings is array (0 to 1) of positive;
  constant spacing : settings := (1, 3);
  constant tolerance : settings := (20, 14);
begin
  pixels(0) <= s_axis_tdata;
  valid(0) <= s_axis_tvalid;
  sof(0) <= s_axis_tuser;
  eol(0) <= s_axis_tlast;
  s_axis_tready <= ready(0);

  surfaces : for i in 0 to 1 generate
    smooth : entity work.axis_surface_pass
      generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT,
                   G_SPACING => spacing(i), G_TOLERANCE => tolerance(i))
      port map (
        aclk => aclk, aresetn => aresetn,
        active_width => active_width, active_height => active_height,
        s_axis_tdata => pixels(i), s_axis_tvalid => valid(i),
        s_axis_tready => ready(i), s_axis_tuser => sof(i), s_axis_tlast => eol(i),
        m_axis_tdata => pixels(i+1), m_axis_tvalid => valid(i+1),
        m_axis_tready => ready(i+1), m_axis_tuser => sof(i+1), m_axis_tlast => eol(i+1)
      );
  end generate;

  render : entity work.flatten3_tone
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT)
    port map (
      aclk => aclk, aresetn => aresetn,
      active_width => active_width, active_height => active_height,
      s_axis_tdata => pixels(2), s_axis_tvalid => valid(2),
      s_axis_tready => ready(2), s_axis_tuser => sof(2), s_axis_tlast => eol(2),
      m_axis_tdata => m_axis_tdata, m_axis_tvalid => m_axis_tvalid,
      m_axis_tready => m_axis_tready, m_axis_tuser => m_axis_tuser, m_axis_tlast => m_axis_tlast
    );
end architecture;
