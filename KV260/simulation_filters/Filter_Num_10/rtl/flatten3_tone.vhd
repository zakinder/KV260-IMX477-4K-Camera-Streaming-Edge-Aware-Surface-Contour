library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pic2_types.all;

-- One aligned centre per handshake. Near RGB and far luma are packed from
-- least to most significant as north, west, east and south. All taps come
-- from the same raw-image neighbourhood as the two surface estimates.
--
-- Revision 2: colour grade (stages 9-12) re-targeted to the Designer6
-- reference. Rev 2 vs rev 1 (from the 8011b51 simulation review): deeper
-- toe and stronger midtone contrast, much gentler neutral pull (rev 1 turned
-- the olive fleece taupe), golden skin hue shift, olive preservation and a
-- stronger vivid-colour boost. Structure/detail path (stages 1-9), ports and the 12-cycle
-- latency are unchanged.
entity flatten3_tone_taps is
  port (
    aclk, aresetn               : in  std_logic;
    s_center_raw, s_center_surface : in std_logic_vector(23 downto 0);
    s_ring_y                    : in  std_logic_vector(63 downto 0);
    s_medium                    : in  integer range -255 to 255;
    s_near                      : in  std_logic_vector(95 downto 0);
    s_far_y                     : in  std_logic_vector(31 downto 0);
    s_valid, s_sof, s_eol       : in  std_logic;
    s_ready                     : out std_logic;
    m_axis_tdata                : out std_logic_vector(23 downto 0);
    m_axis_tvalid               : out std_logic;
    m_axis_tready               : in  std_logic;
    m_axis_tuser, m_axis_tlast  : out std_logic
  );
end entity;

architecture rtl of flatten3_tone_taps is
  type region_t is (flat, textured, contour, hairline);
  subtype response_t is integer range -510 to 510;
  type responses_t is array (0 to 3) of response_t;
  type axis_t is record
    gradient, ridge, witness_a, witness_b : response_t;
    tangent_delta : byte_t;
  end record;
  type axes_t is array (0 to 3) of axis_t;
  type indices_t is array (natural range <>) of natural;
  -- Row-major offsets for horizontal, vertical and the two diagonal normals.
  constant NORMAL  : indices_t(0 to 3) := (1,5,6,4);
  constant TANGENT : indices_t(0 to 3) := (5,1,4,6);
  constant RING    : indices_t(0 to 7) := (6,7,8,11,13,16,17,18);
  constant CROSS2  : indices_t(0 to 3) := (2,10,14,22);

  function ridge_at(p : tap_luma_array_t; center, stride : natural) return response_t is
  begin
    return 2*p(center)-p(center-stride)-p(center+stride);
  end function;

  function measure(p : tap_luma_array_t; stride, tangent_step : natural) return axis_t is
    variable a : axis_t;
  begin
    a.gradient := p(12+stride)-p(12-stride);
    a.ridge := ridge_at(p,12,stride);
    a.witness_a := ridge_at(p,12-tangent_step,stride);
    a.witness_b := ridge_at(p,12+tangent_step,stride);
    a.tangent_delta := largest(magnitude(p(12)-p(12-tangent_step)),
                               magnitude(p(12)-p(12+tangent_step)));
    return a;
  end function;

  function coherent_ridge(a : axis_t) return response_t is
    variable amplitude, agreement : integer;
  begin
    amplitude := magnitude(a.ridge);
    if a.ridge < 0 then agreement := smallest(-a.witness_a,-a.witness_b);
    else agreement := smallest(a.witness_a,a.witness_b);
    end if;
    if amplitude >= 32 and 2*magnitude(a.gradient) <= amplitude and
       4*a.tangent_delta <= amplitude+4 and agreement >= 4 and 4*agreement >= amplitude then
      return a.ridge;
    end if;
    return 0;
  end function;

  function dominant(v : responses_t) return natural is
    variable a, b : natural range 0 to 3;
  begin
    a := 0; b := 2;
    if magnitude(v(1))>magnitude(v(0)) then a := 1; end if;
    if magnitude(v(3))>magnitude(v(2)) then b := 3; end if;
    if magnitude(v(b))>magnitude(v(a)) then return b; end if;
    return a;
  end function;
  type rgb4_t is array (0 to 3) of rgb_t;
  type bytes4_t is array (0 to 3) of byte_t;
  subtype detail_t is integer range -18 to 20;
  subtype mix_num_t is natural range 0 to 1277;
  type mix3_t is array (0 to 2) of mix_num_t;
  subtype gain_t is integer range -16 to 56;
  type chroma3_t is array (0 to 2) of integer range -255 to 255;

  -- c + (c-y)*gain/64 is applied as an additive term: gain -16 keeps 75% of
  -- the chroma, 0 keeps it unchanged, +56 gives 188%.
  function chroma_adjust(c, y : byte_t; gain : gain_t) return integer is
    variable product : signed(15 downto 0);
  begin
    product := to_signed(c-y,9) * to_signed(gain,7);
    return to_integer(product)/64;
  end function;

  function quantized(y : byte_t; step : positive) return byte_t is
  begin
    return smallest(255, ((y + step/2) / step) * step);
  end function;

  -- Designer6 tone curve (rev 2), monotone piecewise-linear; divisions are
  -- by 32 or 16 (shifts). Knots of y -> y+delta:
  --   0->0, 32->16, 64->52, 96->96, 128->142, 160->184, 192->218,
  --   224->242, 255->255.
  -- Rev 1 knots were 32->22, 64->62, 96->104, 128->146: shadows stayed grey
  -- (navy shirt, hair, window slats). Rev 2 deepens the toe and steepens
  -- the midtones; highlights are unchanged.
  function designer_tone(y : byte_t) return integer is
  begin
    if    y < 32  then return -(y*16)/32;
    elsif y < 64  then return -16 + (y-32)*4/32;
    elsif y < 96  then return -12 + (y-64)*12/32;
    elsif y < 128 then return       (y-96)*14/32;
    elsif y < 160 then return 14  + (y-128)*10/32;
    elsif y < 192 then return 24  + (y-160)*2/32;
    elsif y < 224 then return 26  - (y-192)*8/32;
    else               return 18  - (y-224)*9/16;
    end if;
  end function;

  -- floor(n/5) on 0..1277. 5*1639 = 8192+3, so the reciprocal
  -- error stays below 0.1, less than the 0.2 quotient spacing.
  function fifth(n : mix_num_t) return byte_t is
    variable product : unsigned(21 downto 0);
  begin
    product := to_unsigned(n,11) * to_unsigned(1639,11);
    return to_integer(product(20 downto 13));
  end function;

  constant PIPE : positive := 12;
  signal advance : std_logic;
  signal valid_q, sof_q, eol_q : std_logic_vector(1 to PIPE);

  signal c1, surface1, c2, surface2 : rgb_t;
  signal near1, gated2 : rgb4_t;
  signal far1 : bytes4_t;
  signal yc1, ys1 : byte_t;
  signal residual2 : integer range -255 to 255;
  signal span2, max_dist2 : byte_t;
  signal opposite2, line_allowed1, line_allowed2 : boolean;
  signal axes1 : axes_t;
  signal gradients2, ridges2 : responses_t;
  signal medium1, medium2 : integer range -255 to 255;
  signal shadow2 : natural range 0 to 8;
  signal c3, surface3, near3, near4 : rgb_t;
  signal kind3, kind4, kind5 : region_t;
  signal b4, base5, refine_src5, base6, refine6 : rgb_t;
  signal detail3, detail4, detail5, detail6, detail7, detail8, detail9 : detail_t;
  signal numerator7 : mix3_t;
  signal mixed8, mixed9, mixed10, mixed11 : rgb_t;
  signal ym9, span9, ym10 : byte_t;
  signal warm9, olive9, olive10, olive11, skin10, skin11 : natural range 0 to 64;
  signal offset10, offset11 : integer range -80 to 80;
  signal gain10 : gain_t;
  signal cool10, cool11 : natural range 0 to 6;
  signal chroma11 : chroma3_t;
  signal pixel12 : std_logic_vector(23 downto 0);
begin
  advance <= not valid_q(PIPE) or m_axis_tready;
  s_ready <= advance and aresetn;
  m_axis_tvalid <= valid_q(PIPE);
  m_axis_tuser <= sof_q(PIPE);
  m_axis_tlast <= eol_q(PIPE);
  m_axis_tdata <= pixel12;

  process (aclk)
    variable raw, surface, out_color : rgb_t;
    variable lo, hi, far_jump, near_dist, d, ys : byte_t;
    variable contour_test : boolean;
    variable winner : response_t;
    variable patch_luma : tap_luma_array_t;
    variable ring_low, ring_high : byte_t;
    variable chosen : byte_t;
    variable delta : integer range -2 to 2;
    variable warm_mid : natural range 0 to 64;
  begin
    if rising_edge(aclk) then
      if aresetn = '0' then
        valid_q <= (others => '0');
        sof_q <= (others => '0');
        eol_q <= (others => '0');
        pixel12 <= (others => '0');
      elsif advance = '1' then
        valid_q <= s_valid & valid_q(1 to PIPE-1);
        sof_q <= s_sof & sof_q(1 to PIPE-1);
        eol_q <= s_eol & eol_q(1 to PIPE-1);

        raw := unpack(to_integer(unsigned(s_center_raw)));
        surface := unpack(to_integer(unsigned(s_center_surface)));
        c1 <= raw; surface1 <= surface;
        yc1 <= luma(raw); ys1 <= luma(surface);
        medium1 <= s_medium;
        patch_luma := (others => 0);
        patch_luma(12) := luma(raw);
        ring_low := 255; ring_high := 0;
        for i in 0 to 7 loop
          patch_luma(RING(i)) := to_integer(unsigned(s_ring_y(8*i+7 downto 8*i)));
          ring_low := smallest(ring_low,patch_luma(RING(i)));
          ring_high := largest(ring_high,patch_luma(RING(i)));
        end loop;
        line_allowed1 <= ring_low>3 and ring_high<252 and
          smallest(raw(0),smallest(raw(1),raw(2)))>3 and
          largest(raw(0),largest(raw(1),raw(2)))<252 and
          largest(raw(0),largest(raw(1),raw(2)))-smallest(raw(0),smallest(raw(1),raw(2)))<=96;
        for k in 0 to 3 loop
          patch_luma(CROSS2(k)) := luma(unpack(to_integer(unsigned(s_near(24*k+23 downto 24*k)))));
        end loop;
        for k in 0 to 3 loop
          axes1(k) <= measure(patch_luma,NORMAL(k),TANGENT(k));
          near1(k) <= unpack(to_integer(unsigned(s_near(24*k+23 downto 24*k))));
          far1(k) <= to_integer(unsigned(s_far_y(8*k+7 downto 8*k)));
        end loop;

        -- Measure raw structure before any surface blending. RGB distance
        -- detects an isoluminant boundary; opposite pairs detect a gradient.
        lo := yc1;
        hi := yc1;
        near_dist := 0;
        for k in 0 to 3 loop
          gradients2(k) <= axes1(k).gradient;
          ridges2(k) <= coherent_ridge(axes1(k));
          lo := smallest(lo,far1(k)); hi := largest(hi,far1(k));
          d := distance(c1,near1(k));
          near_dist := largest(near_dist,d);
          if d <= 8 + yc1/16 then gated2(k) <= near1(k);
          else gated2(k) <= c1;
          end if;
        end loop;
        line_allowed2 <= line_allowed1;
        medium2 <= medium1;
        -- A small spatial shadow term vanishes on a uniform field.
        shadow2 <= clamp(smallest(64-ys1,hi-yc1),0,8);
        far_jump := largest(magnitude(far1(0)-far1(3)),magnitude(far1(1)-far1(2)));
        opposite2 <= far_jump > 24;
        residual2 <= yc1-ys1;
        span2 <= hi-lo; max_dist2 <= near_dist;
        c2 <= c1; surface2 <= surface1;

        contour_test := opposite2 or magnitude(residual2)>12 or max_dist2>32 or
                        magnitude(gradients2(dominant(gradients2)))>24;
        winner := ridges2(dominant(ridges2));
        if line_allowed2 and winner/=0 then
          kind3 <= hairline;
          detail3 <= clamp(winner/4,-18,18) + shadow2/4;
        elsif contour_test then
          kind3 <= contour;
          detail3 <= clamp(residual2/8,-3,3) + shadow2/4;
        elsif span2<=10 and max_dist2<=12 and magnitude(residual2)<=4 then
          kind3 <= flat;
          detail3 <= 0;
        else
          kind3 <= textured;
          detail3 <= clamp(medium2/4,-3,3) + shadow2/8;
        end if;
        for ch in 0 to 2 loop
          near3(ch) <= (gated2(0)(ch)+gated2(1)(ch)+gated2(2)(ch)+gated2(3)(ch)+2)/4;
        end loop;
        c3 <= c2; surface3 <= surface2;

        for ch in 0 to 2 loop
          case kind3 is
            when flat       => b4(ch) <= surface3(ch);
            when textured   => b4(ch) <= (c3(ch)+7*surface3(ch)+4)/8;
            when hairline   => b4(ch) <= c3(ch);
            when contour    => b4(ch) <= (7*c3(ch)+surface3(ch)+4)/8;
          end case;
        end loop;
        near4 <= near3; kind4 <= kind3; detail4 <= detail3;

        ys := luma(b4);
        delta := 0;
        if kind4=flat then delta := (quantized(ys,16)-ys)/8; end if;
        for ch in 0 to 2 loop
          base5(ch) <= clamp(b4(ch)+delta,0,255);
          case kind4 is
            when flat       => chosen := (near4(ch)+7*b4(ch)+3)/8;
            when textured   => chosen := (near4(ch)+b4(ch)+1)/2;
            when contour | hairline => chosen := b4(ch);
          end case;
          refine_src5(ch) <= (chosen+b4(ch)+1)/2;
        end loop;
        kind5 <= kind4; detail5 <= detail4;

        ys := luma(refine_src5);
        case kind5 is
          when flat       => delta := (quantized(ys,32)-ys)/8;
          when textured   => delta := (quantized(ys,32)-ys)/16;
          when contour | hairline => delta := 0;
        end case;
        for ch in 0 to 2 loop
          refine6(ch) <= clamp(refine_src5(ch)+delta,0,255);
        end loop;
        base6 <= base5; detail6 <= detail5;

        for ch in 0 to 2 loop
          numerator7(ch) <= 2*base6(ch)+3*refine6(ch)+2;
          mixed8(ch) <= fifth(numerator7(ch));
        end loop;
        detail7 <= detail6; detail8 <= detail7;

        mixed9 <= mixed8; ym9 <= luma(mixed8); detail9 <= detail8;
        span9 <= largest(mixed8(0),largest(mixed8(1),mixed8(2))) -
                 smallest(mixed8(0),smallest(mixed8(1),mixed8(2)));
        warm9 <= clamp(2*(mixed8(0)-largest(mixed8(1),mixed8(2))),0,64);
        -- Olive/yellow-green: R and G close together and both above B.
        if magnitude(mixed8(0)-mixed8(1)) <= 16 then
          olive9 <= clamp(2*(smallest(mixed8(0),mixed8(1))-mixed8(2)),0,64);
        else
          olive9 <= 0;
        end if;

        -- Stage A (decisions only).
        --  * offset10 : tone curve + structural detail.
        --  * gain10   : chroma gain. Gentle neutral pull (75%) only for
        --               near-grey pixels; full chroma by span 24, extra
        --               saturation for skin, olive and vivid objects.
        --  * skin10   : warm midtones get a golden shift (less B, a bit G).
        --  * olive10  : olive fabric keeps its green instead of going taupe.
        --  * cool10   : small blue lift confined to highlights.
        mixed10 <= mixed9; ym10 <= ym9;
        offset10 <= designer_tone(ym9) + detail9;
        warm_mid := smallest(warm9,clamp(2*smallest(ym9-40,216-ym9),0,64));
        gain10 <= smallest(56, -16 + clamp(span9-8,0,32)
                  + 3*warm_mid/8 + clamp(span9-64,0,48)/4 + olive9/8);
        skin10 <= warm_mid;
        olive10 <= smallest(olive9,clamp(ym9-24,0,64));
        cool10 <= clamp(ym9-160,0,96)/16;

        -- Stage B: chroma products (one 9x7 signed multiply per channel).
        mixed11 <= mixed10; offset11 <= offset10; cool11 <= cool10;
        skin11 <= skin10; olive11 <= olive10;
        for ch in 0 to 2 loop
          chroma11(ch) <= chroma_adjust(mixed10(ch),ym10,gain10);
        end loop;

        -- Stage C: sum and saturate. Hue terms are small shifts (<=8).
        out_color(0) := clamp(mixed11(0)+offset11+chroma11(0)
                              -cool11/2-olive11/16,0,255);
        out_color(1) := clamp(mixed11(1)+offset11+chroma11(1)
                              +skin11/32+olive11/16,0,255);
        out_color(2) := clamp(mixed11(2)+offset11+chroma11(2)
                              +cool11-skin11/8,0,255);
        pixel12 <= std_logic_vector(to_unsigned(pack(out_color),24));
      end if;
    end if;
  end process;
end architecture;

