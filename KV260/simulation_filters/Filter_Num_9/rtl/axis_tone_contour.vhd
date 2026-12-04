-- =============================================================================
-- Module      : axis_tone_contour  (rev C - cartoon colour processing)
-- Description : Stage 4 of pic2_filter_axis. Same ports, same 5x5 window at
--               spacing s=6 and same 13-cycle latency as rev A, so it drops
--               straight into the existing pic2_filter_axis top level.
--
-- What changed versus rev A (see Filter_Num_9_review.md for the analysis):
--   1. Chroma is now measured around LUMA (C = ch - Y), not around the minimum
--      channel. Rev A pushed every pixel away from its smallest channel, which
--      turned a mild green camera cast into teal/mint on whites and greys.
--   2. Chroma gain now RISES with saturation instead of falling. Rev A gave
--      the largest boost (1.5x) to the most neutral pixels (gain = 256 +
--      (255 - span)), i.e. it amplified the cast. Rev B uses a coring ramp:
--        |C| <= G_CORE_LO               -> gain 0     (neutrals become clean grey)
--        G_CORE_LO < |C| < LO + 16      -> linear ramp 0 .. G_CHROMA_Q8
--        |C| >= G_CORE_LO + 16          -> G_CHROMA_Q8 (default 1.5x)
--   3. Hue-preserving headroom limiter: chroma is scaled by 4/4, 3/4, 2/4 or
--      1/4 (comparators only, no divider) so it never clips a single channel,
--      which is what produced orange skin and cyan shadows in rev A.
--   4. Flat cartoon tone bands: the tone curve table now posterises into
--      G_POSTER_STEP-wide bands (flat centre, short 8-code ramp at each band
--      edge to avoid stair-step rings). Built at elaboration: zero logic cost.
--   5. Stronger, cleaner ink: dark-side gradient ink limit raised from 12 to
--      G_INK_MAX (default 72) so outlines read as black lines.
--
-- rev C (after the rev B simulation results):
--   6. Luma-relative coring: a pixel is treated as neutral when
--      |C| <= G_CORE_LO + Y/16 (ramp 8 codes), so a fixed camera cast on bright walls/whites
--      (larger in absolute codes) is removed as well as on mid-greys.
--   7. Shadow chroma limit: gain <= (Y - G_SHADOW_LO) * 8. The IMX477 shadows
--      carry a cyan/blue cast that rev B boosted into navy/teal hair and
--      face shadows; dark pixels now fade to neutral dark instead.
--   8. Ink is colourless: chroma is halved where ink >= 16 and removed where
--      ink >= 32, so outlines and inked shadow sides are black, not navy.
--   9. Deeper cartoon blacks: ANCHORS(1..3) lowered from 56,81,104 to 36,64,92.
--   All of these use comparators / shifts and a min(), no extra multipliers.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity axis_tone_contour is
  generic (
    G_WIDTH       : positive := 2048;
    G_HEIGHT      : positive := 1152;
    G_SPACING     : positive := 6;
    G_CHROMA_Q8   : integer  := 384;  -- Q8 chroma gain for saturated pixels (384 = 1.5x)
    G_CORE_LO     : integer  := 6;    -- chroma below this is treated as neutral (cast removal)
    G_POSTER_STEP : integer  := 32;   -- luma band width (32 -> 8 flat tone levels)
    G_INK_MAX     : integer  := 72;   -- maximum outline darkening in luma codes
    G_SHADOW_LO   : integer  := 24    -- below this input luma, chroma is removed
  );
  port (
    aclk          : in  std_logic;
    aresetn       : in  std_logic;
    active_width  : in  std_logic_vector(15 downto 0);
    active_height : in  std_logic_vector(15 downto 0);
    s_axis_tdata  : in  std_logic_vector(23 downto 0);
    s_axis_tvalid : in  std_logic;
    s_axis_tready : out std_logic;
    s_axis_tuser  : in  std_logic;
    s_axis_tlast  : in  std_logic;
    m_axis_tdata  : out std_logic_vector(23 downto 0);
    m_axis_tvalid : out std_logic;
    m_axis_tready : in  std_logic;
    m_axis_tuser  : out std_logic;
    m_axis_tlast  : out std_logic
  );
end entity axis_tone_contour;

architecture rtl of axis_tone_contour is

  type anchor_array_t is array (0 to 16) of integer range 0 to 256;
  constant ANCHORS : anchor_array_t := (
      0,  36,  64,  92, 122, 137, 149, 158, 168,   -- rev C: deeper blacks
    180, 191, 201, 212, 223, 234, 245, 256
  );

  type rgb8_t is record
    r : integer range 0 to 255;
    g : integer range 0 to 255;
    b : integer range 0 to 255;
  end record rgb8_t;

  type srgb_t is record
    r : integer range -255 to 255;
    g : integer range -255 to 255;
    b : integer range -255 to 255;
  end record srgb_t;

  type sprod_t is record
    r : integer range -255 * 512 to 255 * 512;
    g : integer range -255 * 512 to 255 * 512;
    b : integer range -255 * 512 to 255 * 512;
  end record sprod_t;

  type tap_rgb_array_t  is array (0 to 24) of rgb8_t;
  type tap_luma_array_t is array (0 to 24) of integer range 0 to 255;

  function to_rgb8(v : std_logic_vector(23 downto 0)) return rgb8_t is
  begin
    return (r => to_integer(unsigned(v(23 downto 16))),
            g => to_integer(unsigned(v(15 downto 8))),
            b => to_integer(unsigned(v(7 downto 0))));
  end function to_rgb8;

  function luma_y(c : rgb8_t) return integer is
  begin
    return (5 * c.r + 9 * c.g + 2 * c.b + 8) / 16;
  end function luma_y;

  function clamp_int(val, lo, hi : integer) return integer is
  begin
    if val < lo then return lo;
    elsif val > hi then return hi;
    else return val;
    end if;
  end function clamp_int;

  function abs_int(v : integer) return integer is
  begin
    if v < 0 then return -v; else return v; end if;
  end function abs_int;

  -- Symmetric round of a signed Q8 product back to integer
  function rnd_q8(p : integer) return integer is
  begin
    if p >= 0 then return (p + 128) / 256;
    else return -((-p + 128) / 256);
    end if;
  end function rnd_q8;

  -- Shadow-lifting curve followed by cartoon posterisation.
  function tone(y_in : integer) return integer is
    variable idx, frc, t, base, f, ramp_w : integer;
  begin
    idx := y_in / 16;
    frc := y_in mod 16;
    if idx = 16 then idx := 15; frc := 16; end if;
    t := clamp_int(ANCHORS(idx) + ((frc * (ANCHORS(idx + 1) - ANCHORS(idx)) + 8) / 16), 0, 255);
    ramp_w := G_POSTER_STEP / 4;                  -- 8 codes for step 32
    base := (t / G_POSTER_STEP) * G_POSTER_STEP;
    f    := t - base;
    if f < G_POSTER_STEP - ramp_w then
      return clamp_int(base + G_POSTER_STEP / 2, 0, 255);              -- flat band
    else                                                               -- soft edge
      return clamp_int(base + G_POSTER_STEP / 2 +
             ((f - (G_POSTER_STEP - ramp_w)) * G_POSTER_STEP) / ramp_w, 0, 255);
    end if;
  end function tone;

  type curve_t is array (0 to 255) of integer range 0 to 255;
  function build_curve return curve_t is
    variable c : curve_t;
  begin
    for i in c'range loop c(i) := tone(i); end loop;
    return c;
  end function;
  constant CURVE : curve_t := build_curve;

  -- Window / metric signals (unchanged from rev A)
  signal y_tap : tap_luma_array_t;
  type pair_lumas_t is array (0 to 3) of integer range 0 to 255;
  signal min_lumas, max_lumas : pair_lumas_t;
  signal axial_v, axial_h : integer range 0 to 1020;
  signal axial_mean, ridge_luma, light_luma : integer range 0 to 255;
  signal center0, center1, center2 : rgb8_t;
  signal yc1, yc2 : integer range 0 to 255;
  signal gx1, gy1 : integer range -1020 to 1020;
  signal grad2 : integer range 0 to 2040;

  signal win_taps_flat : std_logic_vector(25 * 24 - 1 downto 0);
  signal win_taps      : tap_rgb_array_t;
  signal win_valid, win_ready, win_sof, win_eol : std_logic;

  signal advance  : std_logic;
  signal v_pipe   : std_logic_vector(1 to 13) := (others => '0');
  signal sof_pipe : std_logic_vector(1 to 13) := (others => '0');
  signal eol_pipe : std_logic_vector(1 to 13) := (others => '0');

  -- Stage 4
  signal s1_center   : rgb8_t;
  signal s1_y_center : integer range 0 to 255;
  signal s1_grad     : integer range 0 to 2040;
  signal s1_dark_d, s1_rd, s1_rl : integer range -255 to 255;

  -- Stages 5-6 (tone / ink / light)
  signal curve_part, soft_delay : integer range 0 to 255;
  signal ink_part, ridge_part, ink_delay : integer range 0 to 255;
  signal light_part  : integer range 0 to 19;
  signal light_delay : integer range 0 to 255;
  -- Stages 5-6 (chroma about luma)
  signal center_part : rgb8_t;
  signal yc_part     : integer range 0 to 255;
  signal chroma6     : srgb_t;
  -- Stage 7
  signal s7_target   : integer range 0 to 255;
  signal s7_chroma   : srgb_t;
  signal s7_mag      : integer range 0 to 255;
  signal y6, s7_y    : integer range 0 to 255;
  signal ink7        : integer range 0 to 255;
  -- Stage 8
  signal s8_target   : integer range 0 to 255;
  signal s8_chroma   : srgb_t;
  signal s8_gain     : integer range 0 to 512;
  -- Stage 9
  signal s9_target   : integer range 0 to 255;
  signal s9_prod     : sprod_t;
  -- Stage 10
  signal s10_target  : integer range 0 to 255;
  signal s10_rel     : srgb_t;
  -- Stage 11
  signal s11_target  : integer range 0 to 255;
  signal s11_rel     : srgb_t;
  signal s11_pos, s11_neg : integer range 0 to 255;
  -- Stage 12
  signal s12_target  : integer range 0 to 255;
  signal s12_rel     : srgb_t;
  signal s12_k       : integer range 1 to 4;
  -- Stage 13
  signal s4_tdata    : std_logic_vector(23 downto 0) := (others => '0');

begin

  u_win : entity work.axis_window5
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT, G_SPACING => G_SPACING)
    port map (
      aclk => aclk, aresetn => aresetn,
      active_width => active_width, active_height => active_height,
      s_axis_tdata => s_axis_tdata, s_axis_tvalid => s_axis_tvalid,
      s_axis_tready => s_axis_tready, s_axis_tuser => s_axis_tuser,
      s_axis_tlast => s_axis_tlast,
      m_window_data => win_taps_flat, m_valid => win_valid,
      m_ready => win_ready, m_sof => win_sof, m_eol => win_eol);

  gen_unpack : for i in 0 to 24 generate
    win_taps(i) <= to_rgb8(win_taps_flat((i + 1) * 24 - 1 downto i * 24));
  end generate gen_unpack;

  advance   <= (not v_pipe(13)) or m_axis_tready;
  win_ready <= advance;

  m_axis_tdata  <= s4_tdata;
  m_axis_tvalid <= v_pipe(13);
  m_axis_tuser  <= sof_pipe(13);
  m_axis_tlast  <= eol_pipe(13);

  render : process (aclk)
    variable yc, gx, gy     : integer;
    variable v_ink, v_ridge : integer;
    variable v_mag          : integer;
    variable v_gain, v_core : integer;
    variable v_pos, v_neg   : integer;
    variable v_up, v_dn, k  : integer;
    variable o              : srgb_t;
  begin
    if rising_edge(aclk) then
      if aresetn = '0' then
        v_pipe <= (others => '0'); sof_pipe <= (others => '0');
        eol_pipe <= (others => '0'); s4_tdata <= (others => '0');

      elsif advance = '1' then
        v_pipe   <= win_valid & v_pipe(1 to 12);
        sof_pipe <= win_sof   & sof_pipe(1 to 12);
        eol_pipe <= win_eol   & eol_pipe(1 to 12);

        -- ---------------- Stages 1-4 : unchanged edge / ridge metrics -------
        for i in 0 to 24 loop
          y_tap(i) <= luma_y(win_taps(i));
        end loop;
        center0 <= win_taps(12);
        yc := y_tap(12);
        gx := (y_tap(8)  + 2 * y_tap(13) + y_tap(18)) - (y_tap(6) + 2 * y_tap(11) + y_tap(16));
        gy := (y_tap(16) + 2 * y_tap(17) + y_tap(18)) - (y_tap(6) + 2 * y_tap(7)  + y_tap(8));
        axial_v <= y_tap(2)  + y_tap(7)  + y_tap(17) + y_tap(22);
        axial_h <= y_tap(10) + y_tap(11) + y_tap(13) + y_tap(14);
        gx1 <= gx; gy1 <= gy; center1 <= center0; yc1 <= yc;
        min_lumas(0) <= work.pic2_types.smallest(y_tap(2),  y_tap(22));
        max_lumas(0) <= work.pic2_types.largest (y_tap(2),  y_tap(22));
        min_lumas(1) <= work.pic2_types.smallest(y_tap(10), y_tap(14));
        max_lumas(1) <= work.pic2_types.largest (y_tap(10), y_tap(14));
        min_lumas(2) <= work.pic2_types.smallest(y_tap(0),  y_tap(24));
        max_lumas(2) <= work.pic2_types.largest (y_tap(0),  y_tap(24));
        min_lumas(3) <= work.pic2_types.smallest(y_tap(4),  y_tap(20));
        max_lumas(3) <= work.pic2_types.largest (y_tap(4),  y_tap(20));

        axial_mean <= (axial_v + axial_h + 4) / 8;
        ridge_luma <= work.pic2_types.largest(
          work.pic2_types.largest(min_lumas(0), min_lumas(1)),
          work.pic2_types.largest(min_lumas(2), min_lumas(3)));
        light_luma <= work.pic2_types.smallest(
          work.pic2_types.smallest(max_lumas(0), max_lumas(1)),
          work.pic2_types.smallest(max_lumas(2), max_lumas(3)));
        grad2   <= work.pic2_types.magnitude(gx1) + work.pic2_types.magnitude(gy1);
        center2 <= center1; yc2 <= yc1;

        s1_center   <= center2;
        s1_y_center <= yc2;
        s1_grad     <= grad2;
        s1_dark_d   <= axial_mean - yc2;
        s1_rd       <= ridge_luma - yc2;
        s1_rl       <= yc2 - light_luma;

        -- ---------------- Stage 5 : tone lookup, ink, chroma inputs ---------
        curve_part <= CURVE(s1_y_center);
        if s1_dark_d <= 1 then
          v_ink := 0;                       -- only ink the dark side of an edge
        else
          v_ink := clamp_int(clamp_int(s1_grad / 4 - 8, 0, 510) / 2 + s1_dark_d / 2,
                             0, G_INK_MAX);
        end if;
        ink_part    <= v_ink;
        ridge_part  <= clamp_int(s1_rd - 2, 0, 255);
        light_part  <= clamp_int(s1_rl - 3, 0, 19);
        center_part <= s1_center;
        yc_part     <= s1_y_center;

        -- ---------------- Stage 6 : chroma = channel - luma -----------------
        soft_delay <= curve_part;
        v_ridge := clamp_int((3 * ridge_part) / 2, 0, 42);
        if ink_part >= v_ridge then ink_delay <= ink_part; else ink_delay <= v_ridge; end if;
        light_delay <= (3 * light_part) / 4;
        chroma6.r <= center_part.r - yc_part;
        chroma6.g <= center_part.g - yc_part;
        chroma6.b <= center_part.b - yc_part;
        y6        <= yc_part;

        -- ---------------- Stage 7 : target luma and chroma magnitude --------
        s7_target <= clamp_int(soft_delay - ink_delay + light_delay, 0, 255);
        s7_chroma <= chroma6;
        v_mag := abs_int(chroma6.r);
        if abs_int(chroma6.g) > v_mag then v_mag := abs_int(chroma6.g); end if;
        if abs_int(chroma6.b) > v_mag then v_mag := abs_int(chroma6.b); end if;
        s7_mag <= v_mag;
        s7_y   <= y6;
        ink7   <= ink_delay;

        -- ---------------- Stage 8 : coring / saturation gain ----------------
        s8_target <= s7_target;
        s8_chroma <= s7_chroma;
        v_core := G_CORE_LO + s7_y / 16;                       -- luma-relative coring
        if s7_mag <= v_core then
          v_gain := 0;
        elsif s7_mag >= v_core + 8 then
          v_gain := G_CHROMA_Q8;
        else
          v_gain := ((s7_mag - v_core) * G_CHROMA_Q8) / 8;    -- /8 = shift
        end if;
        -- shadow limit (x8 = shift) : dark pixels fade to neutral
        if v_gain > clamp_int((s7_y - G_SHADOW_LO) * 8, 0, 512) then
          v_gain := clamp_int((s7_y - G_SHADOW_LO) * 8, 0, 512);
        end if;
        -- colourless ink
        if ink7 >= 32 then
          v_gain := 0;
        elsif ink7 >= 16 then
          v_gain := v_gain / 2;
        end if;
        s8_gain <= v_gain;

        -- ---------------- Stage 9 : signed chroma x gain --------------------
        s9_target <= s8_target;
        s9_prod.r <= s8_chroma.r * s8_gain;
        s9_prod.g <= s8_chroma.g * s8_gain;
        s9_prod.b <= s8_chroma.b * s8_gain;

        -- ---------------- Stage 10 : Q8 round -------------------------------
        s10_target <= s9_target;
        s10_rel.r  <= clamp_int(rnd_q8(s9_prod.r), -255, 255);
        s10_rel.g  <= clamp_int(rnd_q8(s9_prod.g), -255, 255);
        s10_rel.b  <= clamp_int(rnd_q8(s9_prod.b), -255, 255);

        -- ---------------- Stage 11 : largest excursion up / down ------------
        v_pos := 0; v_neg := 0;
        if s10_rel.r > v_pos then v_pos := s10_rel.r; end if;
        if s10_rel.g > v_pos then v_pos := s10_rel.g; end if;
        if s10_rel.b > v_pos then v_pos := s10_rel.b; end if;
        if -s10_rel.r > v_neg then v_neg := -s10_rel.r; end if;
        if -s10_rel.g > v_neg then v_neg := -s10_rel.g; end if;
        if -s10_rel.b > v_neg then v_neg := -s10_rel.b; end if;
        s11_pos <= v_pos; s11_neg <= v_neg;
        s11_target <= s10_target; s11_rel <= s10_rel;

        -- ---------------- Stage 12 : hue-preserving headroom scale ----------
        v_up := 255 - s11_target;
        v_dn := s11_target;
        k := 1;
        for kk in 4 downto 2 loop
          if kk * s11_pos <= 4 * v_up and kk * s11_neg <= 4 * v_dn and k = 1 then
            k := kk;
          end if;
        end loop;
        s12_k <= k; s12_target <= s11_target; s12_rel <= s11_rel;

        -- ---------------- Stage 13 : rebuild RGB and pack -------------------
        o.r := clamp_int(s12_target + (s12_rel.r * s12_k) / 4, 0, 255);
        o.g := clamp_int(s12_target + (s12_rel.g * s12_k) / 4, 0, 255);
        o.b := clamp_int(s12_target + (s12_rel.b * s12_k) / 4, 0, 255);
        s4_tdata <= std_logic_vector(to_unsigned(o.r, 8)) &
                    std_logic_vector(to_unsigned(o.g, 8)) &
                    std_logic_vector(to_unsigned(o.b, 8));
      end if;
    end if;
  end process render;

end architecture rtl;
