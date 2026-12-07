-- =============================================================================
-- Module      : pic2_filter_axis
-- Description : Core 24-bit RGB888 AXI4-Stream edge-aware surface contour
--               filter engine. Connects the surface, clustering and finishing stages in
--               series via internal AXI4-Stream buses p(0..5), v(0..5), and
--               r(0..5):
--                 p(0) -> [Stage 1: axis_surface_pass,   s=1, tol=20] -> p(1)
--                 p(1) -> [Stage 2: axis_surface_pass,   s=3, tol=14] -> p(2)
--                 p(2) -> [Stage 3: axis_surface_pass,   s=6, tol=10] -> cluster -> p(3)
--                 p(3) -> [Stage 4: axis_tone_contour,   s=6        ] -> p(4)
--                 p(4) -> [Stage 5: axis_contour_finish, s=1        ] -> p(5)
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pic2_filter_axis is
  generic (
    G_WIDTH  : positive := 2048; -- Maximum hardware line-buffer width
    G_HEIGHT : positive := 1152; -- Maximum hardware frame height
    G_MEDIUM_STEP : positive := 3;
    G_COARSE_STEP : positive := 6;
    G_CONTOUR_STEP : positive := 6;
    G_CHROMA_Q8 : natural range 256 to 384 := 256
  );
  port (
    -- Clock, Synchronous Active-Low Reset, and Active Frame Geometry
    aclk          : in  std_logic;                     -- AXI4-Stream system clock
    aresetn       : in  std_logic;                     -- Synchronous active-low reset
    active_width  : in  std_logic_vector(15 downto 0); -- Active frame width in pixels
    active_height : in  std_logic_vector(15 downto 0); -- Active frame height in lines

    -- RGB888 AXI4-Stream Slave Input Interface (Boundary 0)
    s_axis_tdata  : in  std_logic_vector(23 downto 0); -- [23:16]=R, [15:8]=G, [7:0]=B
    s_axis_tvalid : in  std_logic;                     -- Input pixel valid
    s_axis_tready : out std_logic;                     -- Input ready backpressure
    s_axis_tuser  : in  std_logic;                     -- Start-of-Frame (SOF) marker
    s_axis_tlast  : in  std_logic;                     -- End-of-Line (EOL) marker

    -- RGB888 AXI4-Stream Master Output Interface (Boundary 5)
    m_axis_tdata  : out std_logic_vector(23 downto 0); -- Filtered RGB888 output
    m_axis_tvalid : out std_logic;                     -- Output pixel valid
    m_axis_tready : in  std_logic;                     -- Downstream ready backpressure
    m_axis_tuser  : out std_logic;                     -- Output Start-of-Frame (SOF) marker
    m_axis_tlast  : out std_logic                      -- Output End-of-Line (EOL) marker
  );
end entity pic2_filter_axis;

architecture rtl of pic2_filter_axis is

  -- ---------------------------------------------------------------------------
  -- Stage Configuration Constants & Inter-Stage Bus Types
  -- ---------------------------------------------------------------------------
  type int3_array_t is array (0 to 2) of integer;
  constant C_SPACING   : int3_array_t := (1, G_MEDIUM_STEP, G_COARSE_STEP);  -- Multiscale tap spacings s
  constant C_TOLERANCE : int3_array_t := (20, 14, 10); -- Surface score cutoffs

  type pixel_bus_t is array (0 to 5) of std_logic_vector(23 downto 0);

  -- Inter-stage AXI4-Stream signals across boundaries 0 (input) through 5 (output)
  signal p   : pixel_bus_t;                  -- RGB888 pixel buses p(0)..p(5)
  signal v   : std_logic_vector(0 to 5);     -- Valid handshakes v(0)..v(5)
  signal r   : std_logic_vector(0 to 5);     -- Ready handshakes r(0)..r(5)
  signal sof : std_logic_vector(0 to 5);     -- Start-of-Frame sidebands sof(0)..sof(5)
  signal eol : std_logic_vector(0 to 5);     -- End-of-Line sidebands eol(0)..eol(5)

  signal surface_mean : pixel_bus_t;
  signal pass_rgb : pixel_bus_t;
  signal pass_valid, pass_ready, pass_sof, pass_eol : std_logic_vector(0 to 2);
  signal stage_data : pixel_bus_t;
  signal stage_valid, stage_ready, stage_sof, stage_eol : std_logic_vector(0 to 4);

  -- Causal spatial region propagation after tone and contour processing.
  -- Store both measured RGB and the inherited region representative.
  type region_line_t is array (0 to G_WIDTH-1) of std_logic_vector(23 downto 0);
  signal measured_line, region_line : region_line_t;
  signal x_pos : natural range 0 to G_WIDTH-1 := 0;
  signal above_valid, left_valid : std_logic := '0';
  signal left_measured, left_region : std_logic_vector(23 downto 0);
  signal fill_rgb : std_logic_vector(23 downto 0);
  signal fill_valid, fill_sof, fill_eol, fill_ready : std_logic := '0';
  function rgb_distance(a,b : std_logic_vector(23 downto 0)) return natural is
    variable d, mx : integer := 0;
  begin
    for k in 0 to 2 loop
      d := abs(to_integer(unsigned(a(8*k+7 downto 8*k))) -
               to_integer(unsigned(b(8*k+7 downto 8*k))));
      if d > mx then mx := d; end if;
    end loop;
    return mx;
  end function;
begin

  -- ---------------------------------------------------------------------------
  -- External AXI4-Stream Boundary Wiring (Boundary 0 and Boundary 5)
  -- ---------------------------------------------------------------------------
  p(0)          <= s_axis_tdata;
  v(0)          <= s_axis_tvalid;
  s_axis_tready <= r(0);
  sof(0)        <= s_axis_tuser;
  eol(0)        <= s_axis_tlast;

  m_axis_tdata <= fill_rgb;
  m_axis_tvalid <= fill_valid;
  m_axis_tuser <= fill_sof;
  m_axis_tlast <= fill_eol;
  fill_ready <= not fill_valid or m_axis_tready;
  r(5) <= fill_ready;

  region_fill : process(aclk)
    variable current, chosen : std_logic_vector(23 downto 0);
    variable dl, du : natural;
    variable left_ok, up_ok : boolean;
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        fill_valid <= '0'; x_pos <= 0;
        above_valid <= '0'; left_valid <= '0';
      elsif fill_ready='1' then
        fill_valid <= v(5);
        if v(5)='1' then
          current := p(5); chosen := current;
          dl := 256; du := 256;
          if left_valid='1' and sof(5)='0' then
            dl := rgb_distance(current,left_measured);
          end if;
          if above_valid='1' and sof(5)='0' then
            du := rgb_distance(current,measured_line(x_pos));
          end if;
          -- Require agreement with measured neighbors, not just a palette.
          -- Bound drift from the region seed to preserve shading.
          left_ok := false; up_ok := false;
          if dl <= 5 then
            left_ok := rgb_distance(current,left_region) <= 18;
          end if;
          if du <= 5 then
            up_ok := rgb_distance(current,region_line(x_pos)) <= 18;
          end if;
          -- Strong evidence in either direction protects the boundary.
          if dl < 13 or dl=256 then
            if du < 13 or du=256 then
              if left_ok and up_ok then
                if rgb_distance(left_region,region_line(x_pos)) <= 8 then
                  chosen := region_line(x_pos);
                end if;
              elsif left_ok then chosen := left_region;
              elsif up_ok then chosen := region_line(x_pos);
              end if;
            end if;
          end if;
          fill_rgb <= chosen; fill_sof <= sof(5); fill_eol <= eol(5);
          measured_line(x_pos) <= current; region_line(x_pos) <= chosen;
          left_measured <= current; left_region <= chosen;
          left_valid <= not eol(5);
          if sof(5)='1' then above_valid <= '0'; end if;
          if eol(5)='1' then
            x_pos <= 0; above_valid <= '1';
          elsif x_pos < G_WIDTH-1 then x_pos <= x_pos+1;
          end if;
        end if;
      end if;
    end if;
  end process;

  -- ---------------------------------------------------------------------------
  -- An empty skid buffer forwards the current beat. When the receiver stalls,
  -- store the accepted beat and block upstream until the receiver consumes it.
  -- Each upstream READY depends only on its local occupancy register.
  stage_inputs : for i in 0 to 4 generate
    signal occupied : std_logic := '0';
    signal saved_data : std_logic_vector(23 downto 0);
    signal saved_sof, saved_eol : std_logic;
  begin
    r(i) <= not occupied;
    stage_valid(i) <= occupied or v(i);
    stage_data(i) <= saved_data when occupied = '1' else p(i);
    stage_sof(i) <= saved_sof when occupied = '1' else sof(i);
    stage_eol(i) <= saved_eol when occupied = '1' else eol(i);

    process (aclk)
    begin
      if rising_edge(aclk) then
        if aresetn = '0' then
          occupied <= '0';
        elsif stage_ready(i) = '1' then
          occupied <= '0';
        elsif occupied = '0' and v(i) = '1' then
          occupied <= '1';
          saved_data <= p(i);
          saved_sof <= sof(i);
          saved_eol <= eol(i);
        end if;
      end if;
    end process;
  end generate;

  -- Generate    : gen_surfaces
  -- Description : Instantiates the three cascaded edge-aware surface passes
  --               (Stages 1, 2, and 3) with progressively wider tap spacings
  --               (s = 1, 3, 6) and tighter homogeneity tolerances (20, 14, 10).
  -- ---------------------------------------------------------------------------
  gen_surfaces : for idx in 0 to 2 generate
    surfaces : entity work.axis_surface_pass
      generic map (
        G_WIDTH       => G_WIDTH,
        G_HEIGHT      => G_HEIGHT,
        G_SPACING     => C_SPACING(idx),
        G_TOLERANCE   => C_TOLERANCE(idx)
      )
      port map (
        aclk          => aclk,
        aresetn       => aresetn,
        active_width  => active_width,
        active_height => active_height,
        s_axis_tdata  => stage_data(idx),
        s_axis_tvalid => stage_valid(idx),
        s_axis_tready => stage_ready(idx),
        s_axis_tuser  => stage_sof(idx),
        s_axis_tlast  => stage_eol(idx),
        m_surface_mean => surface_mean(idx),
        m_axis_tdata  => pass_rgb(idx),
        m_axis_tvalid => pass_valid(idx),
        m_axis_tready => pass_ready(idx),
        m_axis_tuser  => pass_sof(idx),
        m_axis_tlast  => pass_eol(idx)
      );
    forward_pass : if idx < 2 generate
      p(idx+1) <= pass_rgb(idx); v(idx+1) <= pass_valid(idx);
      pass_ready(idx) <= r(idx+1);
      sof(idx+1) <= pass_sof(idx); eol(idx+1) <= pass_eol(idx);
    end generate;
  end generate gen_surfaces;

  -- ---------------------------------------------------------------------------
  -- Instance    : finish_pixel (Stage 4)
  -- Description : Tone-mapping, Sobel/opposing-pair contour ink & ridge
  --               detection, and Q8 chroma-boosted RGB color reconstruction
  --               operating at coarse tap spacing s = 6 (25x25 footprint).
  -- ---------------------------------------------------------------------------
  -- Consume pass 3 before the next skid buffer so mean and RGB share a transfer.
  cluster : entity work.axis_surface_cluster
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT)
    port map (
      clk => aclk, rst_n => aresetn, active_height => active_height,
      surface_mean => surface_mean(2), s_data => pass_rgb(2), s_valid => pass_valid(2),
      s_ready => pass_ready(2), s_sof => pass_sof(2), s_eol => pass_eol(2),
      m_data => p(3), m_valid => v(3), m_ready => r(3),
      m_sof => sof(3), m_eol => eol(3));

  finish_pixel : entity work.axis_tone_contour
    generic map (
      G_WIDTH       => G_WIDTH,
      G_HEIGHT      => G_HEIGHT,
      G_SPACING     => G_CONTOUR_STEP,
      G_CHROMA_Q8   => G_CHROMA_Q8
    )
    port map (
      aclk          => aclk,
      aresetn       => aresetn,
      active_width  => active_width,
      active_height => active_height,
      s_axis_tdata  => stage_data(3),
      s_axis_tvalid => stage_valid(3),
      s_axis_tready => stage_ready(3),
      s_axis_tuser  => stage_sof(3),
      s_axis_tlast  => stage_eol(3),
      m_axis_tdata  => p(4),
      m_axis_tvalid => v(4),
      m_axis_tready => r(4),
      m_axis_tuser  => sof(4),
      m_axis_tlast  => eol(4)
    );

  -- ---------------------------------------------------------------------------
  -- Instance    : antialias (Stage 5)
  -- Description : Color-limited 5x5 binomial smoothing ([1, 4, 6, 4, 1] weights,
  --               tap spacing s = 1) that softens stair-stepped contour edges
  --               while clamping samples whose channel distance exceeds 28.
  -- ---------------------------------------------------------------------------
  antialias : entity work.axis_contour_finish
    generic map (
      G_WIDTH       => G_WIDTH,
      G_HEIGHT      => G_HEIGHT,
      G_SPACING     => 1
    )
    port map (
      aclk          => aclk,
      aresetn       => aresetn,
      active_width  => active_width,
      active_height => active_height,
      s_axis_tdata  => stage_data(4),
      s_axis_tvalid => stage_valid(4),
      s_axis_tready => stage_ready(4),
      s_axis_tuser  => stage_sof(4),
      s_axis_tlast  => stage_eol(4),
      m_axis_tdata  => p(5),
      m_axis_tvalid => v(5),
      m_axis_tready => r(5),
      m_axis_tuser  => sof(5),
      m_axis_tlast  => eol(5)
    );

end architecture rtl;
