library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pic2_types.all;

-- Flatten3 RGB888 tone, refinement and finish. The two candidates refer to
-- exactly the same centre pixel. Structural decisions use luma AND colour:
-- an isoluminant colour step cannot bleed through the gated neighbour mean.
entity flatten3_tone is
  generic (
    G_WIDTH  : positive := 3840;
    G_HEIGHT : positive := 2160
  );
  port (
    aclk, aresetn                : in  std_logic;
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

architecture rtl of flatten3_tone is
  type index4_t is array (0 to 3) of natural range 0 to 24;
  constant NEAR_TAP : index4_t := (7, 11, 13, 17);
  constant FAR_TAP  : index4_t := (2, 10, 14, 22);
  type rgb4_t is array (0 to 3) of rgb_t;
  type luma4_t is array (0 to 3) of byte_t;
  type mask4_t is array (0 to 3) of boolean;
  subtype mix_num_t is natural range 0 to 1277;
  type mix3_t is array (0 to 2) of mix_num_t;
  type signed_chroma_t is array (0 to 2) of integer range -191 to 191;
  subtype signed_gain_t is integer range -48 to 48;

  -- Chroma gain is Q6, centred on unity. Bound the variable multiplier
  -- to 9 x 7 bits. Integer division preserves truncation towards zero.
  function chroma_adjust(c, y : byte_t; gain_delta : signed_gain_t) return integer is
    variable product : signed(15 downto 0);
  begin
    product := to_signed(c-y,9) * to_signed(gain_delta,7);
    return to_integer(product)/64;
  end function;
  subtype detail_t is integer range -10 to 10;

  -- The caller adds one eighth of the difference between the nearest
  -- quantized level and the input luminance to retain intermediate shading.
  function quantized(y : byte_t; step : positive) return byte_t is
  begin
    return smallest(255, ((y + step/2) / step) * step);
  end function;

  -- Continuous piecewise-linear exposure curve with black/white anchors.
  -- Shift-only slopes lift lower midtones and add a shoulder to highlights.
  function exposure_delta(y : byte_t) return integer is
  begin
    if y < 64 then return y/2;
    elsif y < 128 then return 32 - (y-64)/4;
    elsif y < 192 then return 16 - (y-128)/2;
    else return -((255-y+2)/4);
    end if;
  end function;

  -- Exact floor(n/5) on 0..1277. 5*1639 = 8192+3; the maximum
  -- reciprocal error is < 0.1, smaller than the 0.2 quotient spacing.
  function fifth(n : mix_num_t) return byte_t is
    variable product : unsigned(21 downto 0);
  begin
    product := to_unsigned(n,11) * to_unsigned(1639,11);
    return to_integer(product(20 downto 13));
  end function;

  function tap(bits : std_logic_vector; i : natural) return rgb_t is
  begin
    return unpack(to_integer(unsigned(bits(24*i+23 downto 24*i))));
  end function;

  signal window_bits : std_logic_vector(599 downto 0);
  signal win_valid, win_sof, win_eol, advance : std_logic;
  constant PIPE : positive := 11;
  signal valid_q, sof_q, eol_q : std_logic_vector(1 to PIPE);

  signal c1, c2, c3, c4 : rgb_t;
  signal yc1, yc2, yc3, yc4 : byte_t;
  signal near1, near2 : rgb4_t;
  signal far_y1 : luma4_t;
  signal accept2 : mask4_t;
  signal far_mean2 : byte_t;
  signal opposing_edge2, edge3, edge4 : boolean;
  signal near_mean3, near_mean4 : rgb_t;
  signal yn4 : byte_t;
  signal base4, base5, refine_src5 : rgb_t;
  signal refine_delta5 : integer range -143 to 143;
  signal numerator6 : mix3_t;
  signal mixed7, mixed8, mixed9, mixed10 : rgb_t;
  signal detail3, detail4, detail5, detail6, detail7, detail8 : detail_t;
  signal ym8, span8, ym9 : byte_t;
  signal warm8, warm9, dark9 : natural range 0 to 64;
  signal offset9, offset10 : integer range -55 to 50;
  signal gain_delta9 : signed_gain_t;
  signal chroma10 : signed_chroma_t;
  signal cool9, cool10 : natural range 0 to 12;
  signal pixel11 : std_logic_vector(23 downto 0);
begin
  neighbourhood : entity work.axis_window5
    generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT, G_SPACING => 2)
    port map (
      aclk => aclk, aresetn => aresetn,
      active_width => active_width, active_height => active_height,
      s_axis_tdata => s_axis_tdata, s_axis_tvalid => s_axis_tvalid,
      s_axis_tready => s_axis_tready, s_axis_tuser => s_axis_tuser,
      s_axis_tlast => s_axis_tlast, m_window_data => window_bits,
      m_valid => win_valid, m_ready => advance, m_sof => win_sof, m_eol => win_eol
    );

  advance <= not valid_q(PIPE) or m_axis_tready;
  m_axis_tvalid <= valid_q(PIPE);
  m_axis_tuser <= sof_q(PIPE);
  m_axis_tlast <= eol_q(PIPE);
  m_axis_tdata <= pixel11;

  process (aclk)
    variable centre, out_color : rgb_t;
    variable total : natural range 0 to 1020;
    variable hp : integer range -255 to 255;
    variable q_delta : integer range -8 to 8;
    variable yr, refined : byte_t;
    variable shoulder : natural range 0 to 21;
    variable boost, neutral : natural range 0 to 64;
    variable mid_product : signed(14 downto 0);
    variable cool_product : unsigned(10 downto 0);
  begin
    if rising_edge(aclk) then
      if aresetn = '0' then
        valid_q <= (others => '0');
        sof_q <= (others => '0');
        eol_q <= (others => '0');
        pixel11 <= (others => '0');
      elsif advance = '1' then
        valid_q <= win_valid & valid_q(1 to PIPE-1);
        sof_q <= win_sof & sof_q(1 to PIPE-1);
        eol_q <= win_eol & eol_q(1 to PIPE-1);

        -- 1. Sample the centre and two crosses at radii 2 and 4.
        centre := tap(window_bits, C_CENTER_TAP);
        c1 <= centre;
        yc1 <= luma(centre);
        for k in 0 to 3 loop
          near1(k) <= tap(window_bits, NEAR_TAP(k));
          far_y1(k) <= luma(tap(window_bits, FAR_TAP(k)));
        end loop;

        -- 2. Replace dissimilar neighbours with the centre. Keeping four
        -- slots makes the normalisation a rounded shift, even at a corner.
        c2 <= c1; yc2 <= yc1; near2 <= near1;
        for k in 0 to 3 loop
          accept2(k) <= distance(near1(k), c1) <= 8 + yc1/16;
        end loop;
        far_mean2 <= (far_y1(0)+far_y1(1)+far_y1(2)+far_y1(3)+2)/4;
        opposing_edge2 <= magnitude(far_y1(0)-far_y1(3)) > 24 or
                          magnitude(far_y1(1)-far_y1(2)) > 24;

        -- 3. Test opposite sides AND centre residual so a thin dark or bright
        -- line is protected even when its opposing gradients cancel.
        c3 <= c2; yc3 <= yc2;
        hp := yc2 - far_mean2;
        edge3 <= opposing_edge2 or magnitude(hp) > 12;
        if opposing_edge2 or magnitude(hp) > 12 then
          detail3 <= clamp(hp/2,-10,10);
        else
          detail3 <= 0;
        end if;
        for ch in 0 to 2 loop
          total := 0;
          for k in 0 to 3 loop
            if accept2(k) then total := total + near2(k)(ch);
            else total := total + c2(ch);
            end if;
          end loop;
          near_mean3(ch) <= (total+2)/4;
        end loop;

        -- 4. The base candidate retains centre chroma. Weakly flatten luma
        -- in surfaces, retaining full luminance at structural boundaries.
        c4 <= c3; yc4 <= yc3;
        near_mean4 <= near_mean3; yn4 <= luma(near_mean3);
        edge4 <= edge3; detail4 <= detail3;
        q_delta := (quantized(yc3,16)-yc3)/8;
        for ch in 0 to 2 loop
          if edge3 then base4(ch) <= c3(ch);
          else base4(ch) <= clamp(c3(ch)+q_delta,0,255);
          end if;
        end loop;

        -- 5. The refined candidate uses only local chroma, retaining half the
        -- centre/mean luminance difference and 1/8 of the 32-step residual.
        base5 <= base4; detail5 <= detail4;
        if edge4 then
          refine_src5 <= c4;
          refine_delta5 <= 0;
        else
          yr := (yc4+yn4+1)/2;
          refine_src5 <= near_mean4;
          refine_delta5 <= (yc4-yn4)/2 + (quantized(yr,32)-yr)/8;
        end if;

        -- 6-7. Round each RGB888 lane of the 40% base / 60% refined blend.
        detail6 <= detail5; detail7 <= detail6;
        for ch in 0 to 2 loop
          refined := clamp(refine_src5(ch)+refine_delta5,0,255);
          numerator6(ch) <= 2*base5(ch) + 3*refined + 2;
          mixed7(ch) <= fifth(numerator6(ch));
        end loop;

        -- 8. Warm-channel dominance is a continuous colour difference. It
        -- never identifies a face, selects a palette or depends on position.
        mixed8 <= mixed7; ym8 <= luma(mixed7); detail8 <= detail7;
        span8 <= largest(mixed7(0),largest(mixed7(1),mixed7(2))) -
                 smallest(mixed7(0),smallest(mixed7(1),mixed7(2)));
        warm8 <= clamp(2*(mixed7(0)-largest(mixed7(1),mixed7(2))),0,64);

        -- 9. Limit desaturation to low-chroma highlights; protect the
        -- original warm/cool relationships of shadow detail. Roll off the
        -- shoulder smoothly, returning to white at full scale.
        mixed9 <= mixed8; ym9 <= ym8; warm9 <= warm8;
        dark9 <= clamp(smallest(ym8,128-ym8),0,64);
        shoulder := smallest(largest(0,ym8-192),2*(255-ym8))/2;
        offset9 <= exposure_delta(ym8) + detail8 - shoulder;
        boost := smallest(warm8,clamp(128-ym8,0,64));
        neutral := clamp(smallest(64-span8,ym8-96),0,64);
        gain_delta9 <= 16 + boost/2 - neutral;
        cool9 <= smallest(12,smallest(span8/2,ym8/16));

        -- 10. Modulate shadow lift by at most 8 codes. The colour balance
        -- correction tapers continuously to zero in rich warm surfaces.
        mixed10 <= mixed9;
        mid_product := to_signed(warm9-32,7) * signed('0' & to_unsigned(dark9,7));
        offset10 <= offset9 + to_integer(mid_product)/256;
        cool_product := to_unsigned(cool9,4) * to_unsigned(64-warm9,7);
        cool10 <= to_integer(cool_product(10 downto 6));
        for ch in 0 to 2 loop
          chroma10(ch) <= chroma_adjust(mixed9(ch),ym9,gain_delta9);
        end loop;

        -- 11. Saturate at the RGB888 boundary. All signed intermediate
        -- values remain unclipped until after the final common tone offset.
        out_color(0) := clamp(mixed10(0)+offset10+chroma10(0)-cool10,0,255);
        out_color(1) := clamp(mixed10(1)+offset10+chroma10(1)+cool10/4,0,255);
        out_color(2) := clamp(mixed10(2)+offset10+chroma10(2)+cool10,0,255);
        pixel11 <= std_logic_vector(to_unsigned(pack(out_color),24));
      end if;
    end if;
  end process;
end architecture;
