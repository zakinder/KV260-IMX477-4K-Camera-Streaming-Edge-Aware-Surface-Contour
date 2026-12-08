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
    G_CHROMA_Q8 : natural range 256 to 384 := 256;
    G_EXACT_FILL : boolean := true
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

  signal interior : boolean_vector(0 to 2);
  signal surface_mean : pixel_bus_t;
  signal pass_rgb : pixel_bus_t;
  signal pass_valid, pass_ready, pass_sof, pass_eol : std_logic_vector(0 to 2);
  signal stage_data : pixel_bus_t;
  signal stage_valid, stage_ready, stage_sof, stage_eol : std_logic_vector(0 to 4);

  subtype rgb_t is std_logic_vector(23 downto 0);
  type counts_t is array (0 to 63) of natural range 0 to G_WIDTH*G_HEIGHT;
  type samples_t is array (0 to 63) of rgb_t;
  signal counts : counts_t := (others => 0);
  signal samples : samples_t;
  signal peak : natural range 0 to G_WIDTH*G_HEIGHT := 0;
  signal winner : natural range 0 to 63 := 0;
  signal anchor : rgb_t;
  signal anchor_valid : boolean := false;
  signal taps : std_logic_vector(599 downto 0);
  signal wvalid, wsof, weol : std_logic;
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
  neighborhood : entity work.axis_window5
    generic map (G_WIDTH, G_HEIGHT, 1)
    port map (aclk, aresetn, active_width, active_height,
              p(5), v(5), r(5), sof(5), eol(5),
              taps, wvalid, fill_ready, wsof, weol);

  -- Vote with smooth interiors only. Hold the winning representative for
  -- the entire next frame. No rendered pixel feeds a spatial neighbour.
  region_fill : process(aclk)
    variable pixel, target : rgb_t;
    variable bin_id, detail, votes : natural;
    variable use_target : boolean;
    variable dr, dg, db : integer;
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        fill_valid <= '0';
        counts <= (others => 0);
        peak <= 0;
        anchor_valid <= false;
      elsif fill_ready='1' then
        fill_valid <= wvalid;
        if wvalid='1' then
          pixel := taps(311 downto 288);
          detail := 0;
          for i in 0 to 24 loop
            votes := rgb_distance(pixel,taps(24*i+23 downto 24*i));
            if votes > detail then detail := votes; end if;
          end loop;
          target := anchor;
          use_target := anchor_valid;
          if wsof='1' then
            use_target := peak > 0;
            if use_target then target := samples(winner); end if;
            anchor <= target;
            anchor_valid <= use_target;
            counts <= (others => 0);
            peak <= 0;
          end if;
          dr := to_integer(unsigned(pixel(23 downto 16)));
          dg := to_integer(unsigned(pixel(15 downto 8)));
          db := to_integer(unsigned(pixel(7 downto 0)));
          if detail <= 8 and dr >= 144 and dg >= 144 and db >= 144 and
             abs(dr-dg)<=36 and abs(dg-db)<=36 and abs(dr-db)<=36 then
            bin_id := to_integer(unsigned(pixel(23 downto 22))) * 16 +
                      to_integer(unsigned(pixel(15 downto 14))) * 4 +
                      to_integer(unsigned(pixel(7 downto 6)));
            if wsof='1' then votes := 1;
            else votes := counts(bin_id)+1; end if;
            counts(bin_id) <= votes;
            if votes=1 then samples(bin_id) <= pixel; end if;
            if wsof='1' or votes > peak then
              peak <= votes;
              winner <= bin_id;
            end if;
          end if;
          fill_rgb <= pixel;
          if use_target and detail <= 10 then
            dr := to_integer(unsigned(pixel(23 downto 16)))-to_integer(unsigned(target(23 downto 16)));
            dg := to_integer(unsigned(pixel(15 downto 8)))-to_integer(unsigned(target(15 downto 8)));
            db := to_integer(unsigned(pixel(7 downto 0)))-to_integer(unsigned(target(7 downto 0)));
            if rgb_distance(pixel,target)<=48 and abs(dr-dg)<=12 and
               abs(dg-db)<=12 and abs(dr-db)<=12 then
              fill_rgb <= target;
            end if;
          end if;
          fill_sof <= wsof;
          fill_eol <= weol;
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
        m_interior => interior(idx),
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
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT, G_EXACT_FILL => G_EXACT_FILL)
    port map (
      clk => aclk, rst_n => aresetn, active_height => active_height,
      s_interior => interior(2), surface_mean => surface_mean(2), s_data => pass_rgb(2), s_valid => pass_valid(2),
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
