library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Color correction calibrated on the published PIC1 raster. All channels use
-- decoded RGB bytes. Bias-then-arithmetic-shift matches signed floor division
-- in the Python specification, including negative corrections at half steps.
entity designer10_grade_axis is
  port (
    aclk, aresetn : in std_logic;
    s_axis_tdata : in std_logic_vector(23 downto 0);
    s_axis_tvalid, s_axis_tuser, s_axis_tlast : in std_logic;
    s_axis_tready : out std_logic;
    m_axis_tdata : out std_logic_vector(23 downto 0);
    m_axis_tvalid, m_axis_tuser, m_axis_tlast : out std_logic;
    m_axis_tready : in std_logic
  );
end entity;

architecture rtl of designer10_grade_axis is
  subtype byte_t is natural range 0 to 255;
  subtype weight_t is natural range 0 to 32;
  type pixel_t is record
    r, g, b : byte_t;
  end record;

  function clip(value, low, high : integer) return integer is
  begin
    return minimum(maximum(value, low), high);
  end function;

  function floor_shift(value : integer; bits : natural) return integer is
  begin
    return to_integer(shift_right(to_signed(value, 16), bits));
  end function;

  function round_shift(value : integer; bits : positive) return integer is
  begin
    return floor_shift(value + 2**(bits-1), bits);
  end function;

  type weight_stage_t is record
    rgb : pixel_t;
    y : byte_t;
    neutral : natural range 0 to 16;
    dark, green_gold, amber_green, amber_red, yellow_green, yellow_red : weight_t;
    red_contrast : integer range -32 to 32;
    warm : natural range 0 to 24;
    mid : integer range -8 to 16;
  end record;

  type pigment_stage_t is record
    rgb : pixel_t;
    y : byte_t;
    dark, amber, yellow : weight_t;
    hue : integer range -24 to 24;
    mid : integer range -8 to 16;
  end record;

  type adjustment_stage_t is record
    rgb : pixel_t;
    dark : weight_t;
    lum : integer range -20 to 28;
    shadow_target : integer range -194 to 30;
    red_adjust, green_adjust : natural range 0 to 12;
    blue_adjust : natural range 0 to 64;
  end record;

  type corrected_stage_t is record
    rgb : pixel_t;
    delta : integer range -194 to 30;
    red_adjust, green_adjust : natural range 0 to 12;
    blue_adjust : natural range 0 to 64;
  end record;

  signal weights : weight_stage_t;
  signal pigments : pigment_stage_t;
  signal adjustments : adjustment_stage_t;
  signal correction : corrected_stage_t;
  signal output_rgb : std_logic_vector(23 downto 0);
  signal valid, sof, eol : std_logic_vector(0 to 4) := (others => '0');
  signal advance : std_logic;

  function mix(original : byte_t; displacement : integer) return std_logic_vector is
    variable corrected : byte_t;
  begin
    corrected := clip(original + displacement, 0, 255);
    return std_logic_vector(to_unsigned((original + 3*corrected + 2)/4, 8));
  end function;
begin
  -- A blocked output freezes all five stages, including frame markers.
  advance <= not valid(valid'high) or m_axis_tready;
  s_axis_tready <= advance and aresetn;
  m_axis_tdata <= output_rgb;
  m_axis_tvalid <= valid(valid'high);
  m_axis_tuser <= sof(sof'high);
  m_axis_tlast <= eol(eol'high);

  stages : process (aclk)
    variable p : pixel_t;
    variable y, spread : byte_t;
    variable rg, gb : integer range -255 to 255;
  begin
    if rising_edge(aclk) then
      if aresetn = '0' then
        valid <= (others => '0');
        sof <= (others => '0');
        eol <= (others => '0');
      elsif advance = '1' then
        valid <= s_axis_tvalid & valid(0 to 3);
        sof <= s_axis_tuser & sof(0 to 3);
        eol <= s_axis_tlast & eol(0 to 3);

        if s_axis_tvalid = '1' then
          p.r := to_integer(unsigned(s_axis_tdata(23 downto 16)));
          p.g := to_integer(unsigned(s_axis_tdata(15 downto 8)));
          p.b := to_integer(unsigned(s_axis_tdata(7 downto 0)));
          y := (p.r + 2*p.g + p.b + 2)/4;
          spread := maximum(maximum(p.r,p.g),p.b) - minimum(minimum(p.r,p.g),p.b);
          rg := p.r - p.g;
          gb := p.g - p.b;
          weights.rgb <= p;
          weights.y <= y;
          weights.neutral <= clip(24-spread, 0, 16);
          weights.dark <= clip(96-y, 0, 32);
          weights.red_contrast <= clip(4*rg - 3*gb, -32, 32);
          weights.green_gold <= clip(gb - (y+4)/8, 0, 32);
          weights.warm <= clip(rg, 0, 24);
          weights.mid <= clip(floor_shift(160-y, 3), -12, 12) + 4;
          weights.amber_red <= minimum(clip(rg, 0, 32), clip(64-rg, 0, 32));
          weights.amber_green <= clip(gb, 0, 32);
          weights.yellow_green <= minimum(clip(gb, 0, 32), clip((y+2)/4-gb, 0, 32));
          weights.yellow_red <= clip(24-rg, 0, 32);
        end if;

        if valid(0) = '1' then
          pigments.rgb <= weights.rgb;
          pigments.y <= weights.y;
          pigments.mid <= weights.mid;
          pigments.dark <= round_shift(weights.neutral * weights.dark, 4);
          pigments.hue <= round_shift(weights.red_contrast * weights.warm, 5)
                        + round_shift(weights.green_gold * (24-weights.warm), 5);
          pigments.amber <= round_shift(weights.amber_red * weights.amber_green, 5);
          pigments.yellow <= round_shift(weights.yellow_green * weights.yellow_red, 5);
        end if;

        if valid(1) = '1' then
          adjustments.rgb <= pigments.rgb;
          adjustments.dark <= pigments.dark;
          adjustments.lum <= pigments.mid + round_shift(8*pigments.hue, 4);
          adjustments.shadow_target <= 30 + pigments.y/8 - pigments.y;
          adjustments.red_adjust <= round_shift(4*pigments.amber, 4);
          adjustments.green_adjust <= round_shift(6*pigments.amber, 4);
          adjustments.blue_adjust <= round_shift(8*pigments.amber, 4)
                                   + round_shift(24*pigments.yellow, 4);
        end if;

        if valid(2) = '1' then
          correction.rgb <= adjustments.rgb;
          correction.delta <= adjustments.lum + round_shift(
            adjustments.dark * (adjustments.shadow_target - adjustments.lum), 5);
          correction.red_adjust <= adjustments.red_adjust;
          correction.green_adjust <= adjustments.green_adjust;
          correction.blue_adjust <= adjustments.blue_adjust;
        end if;

        if valid(3) = '1' then
          output_rgb <= mix(correction.rgb.r, correction.delta + correction.red_adjust)
                      & mix(correction.rgb.g, correction.delta - correction.green_adjust)
                      & mix(correction.rgb.b, correction.delta - correction.blue_adjust);
        end if;
      end if;
    end if;
  end process;
end architecture;
