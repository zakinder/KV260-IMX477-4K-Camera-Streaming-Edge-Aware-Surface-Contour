-- Repeat the horizontal/vertical REV6 denoiser on the Filter 3 RGB10 stream.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity rev6_rgb_range_filter is
  generic (
    G_WIDTH  : positive := 2048;
    G_HEIGHT : positive := 1152;
    G_PAIRS  : integer range 1 to 2 := 2
  );
  port (
    aclk          : in std_logic;
    aresetn       : in std_logic;
    s_axis_tdata  : in std_logic_vector(29 downto 0);
    s_axis_tvalid : in std_logic;
    s_axis_tready : out std_logic;
    s_axis_tuser  : in std_logic;
    s_axis_tlast  : in std_logic;
    m_axis_tdata  : out std_logic_vector(29 downto 0);
    m_axis_tvalid : out std_logic;
    m_axis_tready : in std_logic;
    m_axis_tuser  : out std_logic;
    m_axis_tlast  : out std_logic
  );
end entity;

architecture rtl of rev6_rgb_range_filter is
  constant AXIS_COUNT : positive := 2*G_PAIRS;
  subtype word_t is natural range 0 to 2**26-1;
  type word_array_t is array (0 to AXIS_COUNT) of word_t;
  signal words : word_array_t;
  signal valid, ready : std_logic_vector(0 to AXIS_COUNT);
  signal packed_out : std_logic_vector(25 downto 0);
begin
  -- An unasserted input valid leaves pixel data unspecified.
  words(0) <= to_integer(unsigned(std_logic_vector'(s_axis_tuser & s_axis_tlast
                & s_axis_tdata(29 downto 22) & s_axis_tdata(19 downto 12)
                & s_axis_tdata(9 downto 2)))) when s_axis_tvalid='1' else 0;
  valid(0) <= s_axis_tvalid;
  s_axis_tready <= ready(0);

  axes : for axis in 0 to AXIS_COUNT-1 generate
    filter_axis : entity work.portrait_smooth_axis
      generic map (
        G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT, G_STEP => 1,
        G_VERTICAL => (axis mod 2)=1, G_THRESHOLD => 16)
      port map (
        aclk => aclk, aresetn => aresetn, s_word => words(axis),
        s_valid => valid(axis), s_ready => ready(axis),
        m_word => words(axis+1), m_valid => valid(axis+1), m_ready => ready(axis+1),
        m_detail => open, m_ridge => open);
  end generate;

  ready(AXIS_COUNT) <= m_axis_tready;
  m_axis_tvalid <= valid(AXIS_COUNT);
  packed_out <= std_logic_vector(to_unsigned(words(AXIS_COUNT),26));
  m_axis_tuser <= packed_out(25);
  m_axis_tlast <= packed_out(24);
  m_axis_tdata <= packed_out(23 downto 16) & "00" & packed_out(15 downto 8)
                & "00" & packed_out(7 downto 0) & "00";
end architecture;
