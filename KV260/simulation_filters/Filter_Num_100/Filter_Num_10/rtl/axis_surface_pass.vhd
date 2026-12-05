-- =============================================================================
-- Module      : axis_surface_pass
-- Description : Edge-aware 5x5 surface smoothing stage for the Flatten3 core.
--               Evaluates four overlapping 3x3 sub-regions anchored at center
--               tap 12, selects regions within a homogeneity tolerance of the
--               best-matching surface, and blends the resulting surface mean
--               with the center pixel across a 12-cycle stalled-ready pipeline.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pic2_types.all;

-- Registered, window-fed half of the surface pass. Other window producers may
-- share this arithmetic by supplying the same 25 row-major RGB888 samples.
entity axis_surface_math is
  generic (
    G_TOLERANCE : natural  := 20;
    G_AUX_BITS  : positive := 1
  );
  port (
    aclk, aresetn             : in  std_logic;
    s_window_data             : in  std_logic_vector(599 downto 0);
    s_valid, s_sof, s_eol     : in  std_logic;
    s_ready                   : out std_logic;
    m_axis_tdata              : out std_logic_vector(23 downto 0);
    m_axis_tvalid             : out std_logic;
    m_axis_tready             : in  std_logic;
    m_axis_tuser, m_axis_tlast : out std_logic;
    -- Optional pixel context advances and stalls with the corresponding RGB.
    s_aux                     : in  std_logic_vector(G_AUX_BITS-1 downto 0) := (others => '0');
    m_aux                     : out std_logic_vector(G_AUX_BITS-1 downto 0)
  );
end entity;

architecture rtl of axis_surface_math is
  type tag_t is record
    valid, sof, eol : std_logic;
    aux             : std_logic_vector(G_AUX_BITS-1 downto 0);
  end record;
  constant EMPTY : tag_t := ('0', '0', '0', (others => '0'));

  type strip_t is record
    r, g, b : natural range 0 to 765;
    lo, hi  : byte_t;
  end record;
  type strips_t is array (0 to 9) of strip_t;
  type totals_t is array (0 to 3, 0 to 2) of natural range 0 to 2299;
  type colors_t is array (0 to 3) of rgb8_t;
  type bytes_t is array (0 to 3) of byte_t;
  subtype score_t is natural range 0 to 1275;
  type scores_t is array (0 to 3) of score_t;

  type candidate_t is record
    score : score_t;
    color : rgb8_t;
  end record;
  type pair_winners_t is array (0 to 1) of candidate_t;

  -- Each record is one clock boundary. Every arithmetic function consumes
  -- only the previous record and copies the pixel's own tag into its result.
  type taps_stage_t is record
    tag : tag_t;
    rgb : tap_rgb_array_t;
    y   : tap_luma_array_t;
  end record;
  type strips_stage_t is record
    tag    : tag_t;
    center : rgb8_t;
    strips : strips_t;
  end record;
  type sums_stage_t is record
    tag    : tag_t;
    center : rgb8_t;
    totals : totals_t;
    spans  : bytes_t;
  end record;
  type means_stage_t is record
    tag    : tag_t;
    center : rgb8_t;
    means  : colors_t;
    spans  : bytes_t;
  end record;
  type deltas_stage_t is record
    tag    : tag_t;
    center : rgb8_t;
    means  : colors_t;
    spans  : bytes_t;
    deltas : colors_t;
  end record;
  type distances_stage_t is record
    tag       : tag_t;
    center    : rgb8_t;
    means     : colors_t;
    spans     : bytes_t;
    distances : bytes_t;
  end record;
  type scores_stage_t is record
    tag    : tag_t;
    center : rgb8_t;
    means  : colors_t;
    scores : scores_t;
  end record;
  type pairs_stage_t is record
    tag     : tag_t;
    center  : rgb8_t;
    means   : colors_t;
    scores  : scores_t;
    winners : pair_winners_t;
  end record;
  type winner_stage_t is record
    tag    : tag_t;
    center : rgb8_t;
    means  : colors_t;
    scores : scores_t;
    winner : candidate_t;
  end record;
  type surface_stage_t is record
    tag    : tag_t;
    center : rgb8_t;
    mean   : rgb8_t;
  end record;
  type blends_stage_t is record
    tag                : tag_t;
    half, surface      : rgb8_t;
    edge_r, edge_g, edge_b : boolean;
  end record;
  type result_stage_t is record
    tag   : tag_t;
    pixel : std_logic_vector(23 downto 0);
  end record;

  function unpack_taps(bits : std_logic_vector; tag : tag_t) return taps_stage_t is
    variable result : taps_stage_t;
  begin
    result.tag := tag;
    for i in result.rgb'range loop
      result.rgb(i) := to_rgb8(bits(24*i+23 downto 24*i));
      result.y(i) := luma_y(result.rgb(i));
    end loop;
    return result;
  end;

  function row_strips(input : taps_stage_t) return strips_stage_t is
    variable result : strips_stage_t;
    variable k : natural range 0 to 22;
    variable a, b, c : rgb8_t;
  begin
    result.tag := input.tag;
    result.center := input.rgb(C_CENTER_TAP);
    for row in 0 to 4 loop
      for side in 0 to 1 loop
        k := 5*row + 2*side;
        a := input.rgb(k); b := input.rgb(k+1); c := input.rgb(k+2);
        result.strips(2*row+side) := (
          r => a.r+b.r+c.r, g => a.g+b.g+c.g, b => a.b+b.b+c.b,
          lo => smallest(input.y(k), smallest(input.y(k+1), input.y(k+2))),
          hi => largest(input.y(k), largest(input.y(k+1), input.y(k+2))));
      end loop;
    end loop;
    return result;
  end;

  function sum_regions(input : strips_stage_t) return sums_stage_t is
    variable result : sums_stage_t;
    variable k : natural range 0 to 5;
    variable a, b, c : strip_t;
  begin
    result.tag := input.tag;
    result.center := input.center;
    for q in 0 to 3 loop
      k := 4*(q/2) + q mod 2;
      a := input.strips(k); b := input.strips(k+2); c := input.strips(k+4);
      result.totals(q,0) := a.r+b.r+c.r+4;
      result.totals(q,1) := a.g+b.g+c.g+4;
      result.totals(q,2) := a.b+b.b+c.b+4;
      result.spans(q) := largest(a.hi, largest(b.hi,c.hi)) -
                         smallest(a.lo, smallest(b.lo,c.lo));
    end loop;
    return result;
  end;

  function mean_regions(input : sums_stage_t) return means_stage_t is
    variable result : means_stage_t;
  begin
    result.tag := input.tag;
    result.center := input.center;
    result.spans := input.spans;
    for q in 0 to 3 loop
      -- Exact /9 over the range 0..2299, with rounding bias already in totals.
      result.means(q) := ((input.totals(q,0)*3641)/32768,
                          (input.totals(q,1)*3641)/32768,
                          (input.totals(q,2)*3641)/32768);
    end loop;
    return result;
  end;

  function channel_deltas(input : means_stage_t) return deltas_stage_t is
    variable result : deltas_stage_t;
  begin
    result.tag := input.tag;
    result.center := input.center;
    result.means := input.means;
    result.spans := input.spans;
    for q in 0 to 3 loop
      result.deltas(q) := (magnitude(input.means(q).r-input.center.r),
                           magnitude(input.means(q).g-input.center.g),
                           magnitude(input.means(q).b-input.center.b));
    end loop;
    return result;
  end;

  function max_distances(input : deltas_stage_t) return distances_stage_t is
    variable result : distances_stage_t;
  begin
    result.tag := input.tag;
    result.center := input.center;
    result.means := input.means;
    result.spans := input.spans;
    for q in 0 to 3 loop
      result.distances(q) := largest(input.deltas(q).r,
                                     largest(input.deltas(q).g, input.deltas(q).b));
    end loop;
    return result;
  end;

  function score_regions(input : distances_stage_t) return scores_stage_t is
    variable result : scores_stage_t;
  begin
    result.tag := input.tag;
    result.center := input.center;
    result.means := input.means;
    for q in 0 to 3 loop
      result.scores(q) := 2*input.spans(q) + 3*input.distances(q);
    end loop;
    return result;
  end;

  function select_pairs(input : scores_stage_t) return pairs_stage_t is
    variable result : pairs_stage_t;
    variable k : natural range 0 to 3;
  begin
    result.tag := input.tag;
    result.center := input.center;
    result.means := input.means;
    result.scores := input.scores;
    for pair in 0 to 1 loop
      k := 2*pair;
      -- Equal scores retain the earlier quadrant at both selection levels.
      if input.scores(k+1) < input.scores(k) then k := k+1; end if;
      result.winners(pair) := (input.scores(k), input.means(k));
    end loop;
    return result;
  end;

  function select_winner(input : pairs_stage_t) return winner_stage_t is
    variable result : winner_stage_t;
  begin
    result.tag := input.tag;
    result.center := input.center;
    result.means := input.means;
    result.scores := input.scores;
    if input.winners(1).score < input.winners(0).score then
      result.winner := input.winners(1);
    else
      result.winner := input.winners(0);
    end if;
    return result;
  end;

  function average_surface(input : winner_stage_t; tolerance : natural) return surface_stage_t is
    variable slots : colors_t;
    variable mean : rgb8_t;
  begin
    for q in 0 to 3 loop
      if input.scores(q) <= input.winner.score + tolerance then
        slots(q) := input.means(q);
      else
        slots(q) := input.winner.color;
      end if;
    end loop;
    mean := ((slots(0).r+slots(1).r+slots(2).r+slots(3).r+2)/4,
             (slots(0).g+slots(1).g+slots(2).g+slots(3).g+2)/4,
             (slots(0).b+slots(1).b+slots(2).b+slots(3).b+2)/4);
    return (input.tag, input.center, mean);
  end;

  function compute_blends(input : surface_stage_t) return blends_stage_t is
    variable c, m : rgb8_t;
  begin
    c := input.center; m := input.mean;
    return (tag => input.tag,
            half => ((m.r+c.r+1)/2, (m.g+c.g+1)/2, (m.b+c.b+1)/2),
            surface => ((7*m.r+c.r+4)/8, (7*m.g+c.g+4)/8, (7*m.b+c.b+4)/8),
            edge_r => magnitude(m.r-c.r)>24,
            edge_g => magnitude(m.g-c.g)>24,
            edge_b => magnitude(m.b-c.b)>24);
  end;

  function output_pixel(input : blends_stage_t) return result_stage_t is
  begin
    if input.edge_r or input.edge_g or input.edge_b then
      return (input.tag, to_slv24(input.half));
    end if;
    return (input.tag, to_slv24(input.surface));
  end;

  signal advance : std_logic;
  signal s01 : taps_stage_t;
  signal s02 : strips_stage_t;
  signal s03 : sums_stage_t;
  signal s04 : means_stage_t;
  signal s05 : deltas_stage_t;
  signal s06 : distances_stage_t;
  signal s07 : scores_stage_t;
  signal s08 : pairs_stage_t;
  signal s09 : winner_stage_t;
  signal s10 : surface_stage_t;
  signal s11 : blends_stage_t;
  signal s12 : result_stage_t := (EMPTY, (others=>'0'));
begin
  s_ready <= advance;
  advance <= (not s12.tag.valid) or m_axis_tready;
  m_axis_tvalid <= s12.tag.valid;
  m_axis_tuser  <= s12.tag.sof;
  m_axis_tlast  <= s12.tag.eol;
  m_axis_tdata  <= s12.pixel;
  m_aux         <= s12.tag.aux;

  pipeline : process(aclk)
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        s01.tag <= EMPTY; s02.tag <= EMPTY; s03.tag <= EMPTY;
        s04.tag <= EMPTY; s05.tag <= EMPTY; s06.tag <= EMPTY;
        s07.tag <= EMPTY; s08.tag <= EMPTY; s09.tag <= EMPTY;
        s10.tag <= EMPTY; s11.tag <= EMPTY; s12 <= (EMPTY, (others=>'0'));
      elsif advance='1' then
        s01 <= unpack_taps(s_window_data, (s_valid, s_sof, s_eol, s_aux));
        s02 <= row_strips(s01);
        s03 <= sum_regions(s02);
        s04 <= mean_regions(s03);
        s05 <= channel_deltas(s04);
        s06 <= max_distances(s05);
        s07 <= score_regions(s06);
        s08 <= select_pairs(s07);
        s09 <= select_winner(s08);
        s10 <= average_surface(s09, G_TOLERANCE);
        s11 <= compute_blends(s10);
        s12 <= output_pixel(s11);
      end if;
    end if;
  end process;
end architecture rtl;

library ieee;
use ieee.std_logic_1164.all;

entity axis_surface_pass is
  generic (
    G_WIDTH     : positive := 2048; -- Maximum frame width for UltraRAM line buffers
    G_HEIGHT    : positive := 1152; -- Maximum frame height
    G_SPACING   : positive := 1;    -- Tap spacing s (1 = 5x5, 3 = 13x13, 6 = 25x25)
    G_TOLERANCE : natural  := 20    -- Score cutoff offset (20, 14, or 10)
  );
  port (
    -- Clock, Reset, and Frame Geometry
    aclk          : in  std_logic;                     -- AXI4-Stream system clock
    aresetn       : in  std_logic;                     -- Synchronous active-low reset
    active_width  : in  std_logic_vector(15 downto 0); -- Active frame width
    active_height : in  std_logic_vector(15 downto 0); -- Active frame height

    -- AXI4-Stream Input Interface
    s_axis_tdata  : in  std_logic_vector(23 downto 0); -- Input RGB888 [23:16]=R, [15:8]=G, [7:0]=B
    s_axis_tvalid : in  std_logic;                     -- Input data valid
    s_axis_tready : out std_logic;                     -- Input ready backpressure
    s_axis_tuser  : in  std_logic;                     -- Start-of-Frame (SOF) marker
    s_axis_tlast  : in  std_logic;                     -- End-of-Line (EOL) marker

    -- AXI4-Stream Output Interface
    m_axis_tdata  : out std_logic_vector(23 downto 0); -- Filtered RGB888 output
    m_axis_tvalid : out std_logic;                     -- Output data valid
    m_axis_tready : in  std_logic;                     -- Downstream ready
    m_axis_tuser  : out std_logic;                     -- Output SOF marker
    m_axis_tlast  : out std_logic                      -- Output EOL marker
  );
end entity axis_surface_pass;

architecture rtl of axis_surface_pass is
  signal bits : std_logic_vector(599 downto 0);
  signal valid, ready, sof, eol : std_logic;
begin
  window : entity work.axis_window5
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT, G_SPACING => G_SPACING)
    port map (
      aclk => aclk, aresetn => aresetn,
      active_width => active_width, active_height => active_height,
      s_axis_tdata => s_axis_tdata, s_axis_tvalid => s_axis_tvalid,
      s_axis_tready => s_axis_tready, s_axis_tuser => s_axis_tuser, s_axis_tlast => s_axis_tlast,
      m_window_data => bits, m_valid => valid, m_ready => ready, m_sof => sof, m_eol => eol);

  surface : entity work.axis_surface_math
    generic map (G_TOLERANCE => G_TOLERANCE)
    port map (
      aclk => aclk, aresetn => aresetn,
      s_window_data => bits, s_valid => valid, s_ready => ready, s_sof => sof, s_eol => eol,
      m_axis_tdata => m_axis_tdata, m_axis_tvalid => m_axis_tvalid,
      m_axis_tready => m_axis_tready, m_axis_tuser => m_axis_tuser, m_axis_tlast => m_axis_tlast,
      m_aux => open);
end architecture;
