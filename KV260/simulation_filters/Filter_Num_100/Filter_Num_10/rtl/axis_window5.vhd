-- Compatibility adapter for the original Filter_Num_1 row-major 5x5 window.
-- History, border replication and the AXI handshake are implemented once.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.video_tap_layout.all;

entity axis_window5 is
  generic (
    G_WIDTH   : positive := 2048; -- Maximum supported horizontal frame width
    G_HEIGHT  : positive := 1152; -- Maximum supported vertical frame height
    G_SPACING : positive := 1     -- Horizontal and vertical tap spacing
  );
  port (
    -- Clock, Synchronous Active-Low Reset, and Active Frame Dimensions
    aclk          : in  std_logic;                      -- AXI4-Stream system clock
    aresetn       : in  std_logic;                      -- Synchronous active-low reset
    active_width  : in  std_logic_vector(15 downto 0);  -- Active frame width in pixels
    active_height : in  std_logic_vector(15 downto 0);  -- Active frame height in lines

    -- AXI4-Stream Pixel Input Interface
    s_axis_tdata  : in  std_logic_vector(23 downto 0);  -- Input RGB888 pixel
    s_axis_tvalid : in  std_logic;                      -- Input pixel valid
    s_axis_tready : out std_logic;                      -- Input ready backpressure
    s_axis_tuser  : in  std_logic;                      -- Start-of-Frame (SOF) marker
    s_axis_tlast  : in  std_logic;                      -- End-of-Line (EOL) marker

    -- 25-Tap Window Output Interface (Row-Major 0..24, Center = Tap 12)
    m_window_data : out std_logic_vector(600 - 1 downto 0); -- 25 x 24-bit RGB888 taps
    m_valid       : out std_logic;                          -- Window valid
    m_ready       : in  std_logic;                          -- Downstream pipeline ready
    m_sof         : out std_logic;                          -- Output SOF at center (0,0)
    m_eol         : out std_logic                           -- Output EOL at last column
  );
end entity axis_window5;

architecture rtl of axis_window5 is
  subtype grid_t is offsets_t(0 to 24);
  function coordinates(horizontal : boolean) return grid_t is
    variable result : grid_t;
  begin
    for i in result'range loop
      if horizontal then result(i) := ((i mod 5)-2)*G_SPACING;
      else result(i) := ((i/5)-2)*G_SPACING;
      end if;
    end loop;
    return result;
  end function;
  constant X : grid_t := coordinates(true);
  constant Y : grid_t := coordinates(false);
begin
  history : entity work.axis_multiscale_window
    generic map (
      G_WIDTH=>G_WIDTH, G_HEIGHT=>G_HEIGHT, G_MAX_RADIUS=>2*G_SPACING,
      G_RGB_X=>X, G_RGB_Y=>Y
    )
    port map (
      aclk=>aclk, aresetn=>aresetn, active_width=>active_width, active_height=>active_height,
      s_axis_tdata=>s_axis_tdata, s_axis_tvalid=>s_axis_tvalid, s_axis_tready=>s_axis_tready,
      s_axis_tuser=>s_axis_tuser, s_axis_tlast=>s_axis_tlast,
      m_rgb=>m_window_data, m_luma=>open, m_valid=>m_valid, m_ready=>m_ready,
      m_sof=>m_sof, m_eol=>m_eol
    );
end architecture;
