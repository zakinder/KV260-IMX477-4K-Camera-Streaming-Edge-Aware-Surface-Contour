library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.video_tap_layout.all;
use work.pic2_types.all;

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
  -- The two 5x5 grids share exactly their centre tap. Cardinal radius-2
  -- samples already exist on the fine grid. Only the outer lumas are extra.
  subtype grid_layout_t is offsets_t(0 to 48);
  function broad_index(i : natural) return natural is
  begin
    if i=12 then return 12;
    elsif i<12 then return i+25;
    else return i+24;
    end if;
  end function;
  function grid_coordinates(horizontal : boolean) return grid_layout_t is
    variable layout : grid_layout_t;
    variable offset : integer;
  begin
    for i in 0 to 24 loop
      if horizontal then offset := (i mod 5)-2;
      else offset := (i/5)-2;
      end if;
      layout(i) := offset;
      layout(broad_index(i)) := 3*offset;
    end loop;
    return layout;
  end function;
  constant RGB_X : grid_layout_t := grid_coordinates(true);
  constant RGB_Y : grid_layout_t := grid_coordinates(false);
  constant FAR_X : offsets_t(0 to 3) := (0,-4,4,0);
  constant FAR_Y : offsets_t(0 to 3) := (-4,0,0,4);
  type tap_index_t is array (0 to 3) of natural;
  constant NEAR_INDEX : tap_index_t := (2,10,14,22);
  type ring_indices_t is array (0 to 7) of natural;
  constant RING_INDEX : ring_indices_t := (6,7,8,11,13,16,17,18);
  signal ring_in, ring_out, tone_ring : std_logic_vector(63 downto 0);
  signal medium_band : integer range -255 to 255;
  subtype pixel_t is std_logic_vector(23 downto 0);
  -- The fine lane carries the unfiltered centre and both cardinal crosses as
  -- a sideband, preserving their transaction alignment through all arithmetic.
  subtype context_t is std_logic_vector(151 downto 0);
  signal raw_taps : std_logic_vector(24*49-1 downto 0);
  signal near_taps : std_logic_vector(95 downto 0);
  signal far_luma : std_logic_vector(31 downto 0);
  signal fine_taps, broad_taps : std_logic_vector(599 downto 0);
  signal context_in, context_out, tone_context : context_t;
  signal window_valid, window_ready, window_sof, window_eol : std_logic;
  signal fine_pixel, broad_pixel, surface_pixel : pixel_t;
  signal fine_valid, fine_sof, fine_eol : std_logic;
  signal broad_ready, broad_valid, broad_sof, broad_eol : std_logic;
  signal join_ready, join_valid, join_sof, join_eol, tone_ready : std_logic;
begin
  history : entity work.axis_multiscale_window
    generic map (G_WIDTH=>G_WIDTH,G_HEIGHT=>G_HEIGHT,G_MAX_RADIUS=>6,
                 G_RGB_X=>RGB_X,G_RGB_Y=>RGB_Y,G_LUMA_X=>FAR_X,G_LUMA_Y=>FAR_Y)
    port map (aclk=>aclk,aresetn=>aresetn,active_width=>active_width,active_height=>active_height,
              s_axis_tdata=>s_axis_tdata,s_axis_tvalid=>s_axis_tvalid,s_axis_tready=>s_axis_tready,
              s_axis_tuser=>s_axis_tuser,s_axis_tlast=>s_axis_tlast,
              m_rgb=>raw_taps,m_luma=>far_luma,m_valid=>window_valid,m_ready=>window_ready,
              m_sof=>window_sof,m_eol=>window_eol);

  grids : for i in 0 to 24 generate
    constant B : natural := broad_index(i);
  begin
    fine_taps(24*i+23 downto 24*i) <= raw_taps(24*i+23 downto 24*i);
    broad_taps(24*i+23 downto 24*i) <= raw_taps(24*B+23 downto 24*B);
  end generate;
  near_cross : for i in 0 to 3 generate
    constant N : natural := NEAR_INDEX(i);
  begin
    near_taps(24*i+23 downto 24*i) <= raw_taps(24*N+23 downto 24*N);
  end generate;
  -- The 3x3 ring already lives on the fine grid. Route these luminances
  -- through the broad lane's tagged pipeline alongside the same center.
  ring_samples : for i in RING_INDEX'range generate
    constant k : natural := RING_INDEX(i);
  begin
    ring_in(8*i+7 downto 8*i) <= std_logic_vector(to_unsigned(
      luma(unpack(to_integer(unsigned(fine_taps(24*k+23 downto 24*k))))),8));
  end generate;
  context_in <= far_luma & near_taps & raw_taps(24*12+23 downto 24*12);

  fine : entity work.axis_surface_math
    generic map (G_TOLERANCE=>20,G_AUX_BITS=>context_t'length)
    port map (aclk=>aclk,aresetn=>aresetn,s_window_data=>fine_taps,
              s_aux=>context_in,m_aux=>context_out,s_valid=>window_valid,s_ready=>window_ready,
              s_sof=>window_sof,s_eol=>window_eol,m_axis_tdata=>fine_pixel,m_axis_tvalid=>fine_valid,
              m_axis_tready=>join_ready,m_axis_tuser=>fine_sof,m_axis_tlast=>fine_eol);
  broad : entity work.axis_surface_math
    generic map (G_TOLERANCE=>14,G_AUX_BITS=>ring_in'length)
    port map (aclk=>aclk,aresetn=>aresetn,s_window_data=>broad_taps,s_aux=>ring_in,m_aux=>ring_out,
              s_valid=>window_valid,s_ready=>broad_ready,s_sof=>window_sof,s_eol=>window_eol,
              m_axis_tdata=>broad_pixel,m_axis_tvalid=>broad_valid,m_axis_tready=>join_ready,
              m_axis_tuser=>broad_sof,m_axis_tlast=>broad_eol);

  -- Both lanes share ingress valid, egress ready and the identical stage
  -- sequence. They advance together even through empty slots and backpressure.
  join_ready <= not join_valid or tone_ready;
  merge : process(aclk)
    variable total : unsigned(8 downto 0);
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        join_valid<='0'; join_sof<='0'; join_eol<='0';
      elsif join_ready='1' then
        join_valid<=fine_valid; join_sof<=fine_sof; join_eol<=fine_eol;
        tone_context <= context_out;
        tone_ring <= ring_out;
        medium_band <= luma(unpack(to_integer(unsigned(fine_pixel)))) -
                       luma(unpack(to_integer(unsigned(broad_pixel))));
        for c in 0 to 2 loop
          total := resize(unsigned(fine_pixel(8*c+7 downto 8*c)),9) +
                   resize(unsigned(broad_pixel(8*c+7 downto 8*c)),9) + 1;
          surface_pixel(8*c+7 downto 8*c) <= std_logic_vector(total(8 downto 1));
        end loop;
      end if;
      -- synthesis translate_off
      if aresetn='1' then
        assert window_ready=broad_ready and fine_valid=broad_valid report "Surface lane handshake mismatch" severity failure;
        if fine_valid='1' then
          assert fine_sof=broad_sof and fine_eol=broad_eol report "Surface lane marker mismatch" severity failure;
        end if;
      end if;
      -- synthesis translate_on
    end if;
  end process;

  render : entity work.flatten3_tone_taps
    port map (aclk=>aclk,aresetn=>aresetn,s_center_raw=>tone_context(23 downto 0),
              s_center_surface=>surface_pixel,s_ring_y=>tone_ring,s_medium=>medium_band,
              s_near=>tone_context(119 downto 24),
              s_far_y=>tone_context(151 downto 120),s_valid=>join_valid,s_ready=>tone_ready,
              s_sof=>join_sof,s_eol=>join_eol,m_axis_tdata=>m_axis_tdata,
              m_axis_tvalid=>m_axis_tvalid,m_axis_tready=>m_axis_tready,
              m_axis_tuser=>m_axis_tuser,m_axis_tlast=>m_axis_tlast);
end architecture;
