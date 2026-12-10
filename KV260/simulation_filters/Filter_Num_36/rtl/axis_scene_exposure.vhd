library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pic2_types.all;

-- Meter the native RGB stream on an 8 by 8 grid. A metering-only frame can
-- precede a replay of a still image. Normal video uses the last complete frame.
--
-- COLOR UPDATE (rev B)
--   * Adds a gray-world automatic white balance (AWB). Only "gray candidate"
--     samples are used: not clipped (max channel <= 235), not black
--     (luma >= 24) and low chroma (max-min <= 48). Red and blue gains are
--     G/R and G/B of those samples, applied at 3/4 strength and clamped to
--     0.80 .. 1.40 (Q8 205 .. 358). Green is the reference channel.
--   * Removes the old one-sided "warm" term (red up / blue down), which always
--     pushed neutrals towards yellow/orange.
--   * Too few gray candidates (< 1/64 of the samples) -> AWB falls back to unity.
--   * The two divisions run on a 10-cycle sequential divider per channel, so
--     the inter-frame gap is now about 24 cycles (TREADY low) instead of 2.
entity axis_scene_exposure is
  generic (G_WIDTH : positive := 2048; G_HEIGHT : positive := 1152);
  port (
    aclk, aresetn : in std_logic;
    s_axis_tdata : in std_logic_vector(23 downto 0);
    s_axis_tvalid, s_axis_tuser, s_axis_tlast : in std_logic;
    s_axis_tready : out std_logic;
    s_axis_meter_only : in std_logic;
    m_axis_tdata : out std_logic_vector(23 downto 0);
    m_axis_tvalid, m_axis_tuser, m_axis_tlast : out std_logic;
    m_axis_tready : in std_logic
  );
end entity;

architecture rtl of axis_scene_exposure is
  constant STRIDE : positive := 8;
  constant SAMPLES : positive := ((G_WIDTH+STRIDE-1)/STRIDE)*((G_HEIGHT+STRIDE-1)/STRIDE);
  constant UNITY : positive := 256; -- Q8
  constant KNEE : natural := 70;
  constant ROLLOFF : positive := 33;

  -- AWB parameters
  constant GRAY_MIN_Y    : natural := 24;
  constant GRAY_MAX_CH   : natural := 235;
  constant GRAY_MAX_SPAN : natural := 48;
  constant MIN_GRAY      : positive := largest(1, SAMPLES/64);
  -- COLOR UPDATE (rev C): wider white-balance range, full-strength correction.
  constant WB_MIN        : natural := 179;  -- 0.70
  constant WB_MAX        : natural := 410;  -- 1.60
  constant MAX_GAIN      : natural := 511;

  type gain_vector_t is array (0 to 2) of natural range 0 to MAX_GAIN;
  type gain_table_t is array (0 to 255) of natural range 0 to UNITY;
  function make_curve return gain_table_t is
    variable table : gain_table_t;
    variable denominator : positive;
  begin
    for y in table'range loop
      denominator := ROLLOFF+largest(0,y-KNEE);
      table(y) := largest(64,(UNITY*ROLLOFF+denominator/2)/denominator);
    end loop;
    return table;
  end function;
  constant GAIN_CURVE : gain_table_t := make_curve;

  type state_t is (collect, average, div_start, div_run, configure);
  type sums_t is array (0 to 2) of natural range 0 to 255*SAMPLES;
  type products_t is array (0 to 2) of natural range 0 to 255*MAX_GAIN;
  type ratio_t is array (0 to 1) of natural range 0 to 1023; -- Q8 G/R, G/B
  signal state : state_t := collect;
  signal sum_rgb, gray_sum : sums_t := (others=>0);
  signal gray_count : natural range 0 to SAMPLES := 0;
  signal mean_rgb : rgb_t := (others=>0);
  signal gain_q8 : gain_vector_t := (others=>UNITY);
  -- COLOR UPDATE (rev F): exposure-only gain, used to fade WB in shadows
  signal base_q8 : natural range 0 to 1023 := UNITY;
  signal frame_lift, pixel_lift : natural range 0 to 20 := 0;
  signal x : natural range 0 to G_WIDTH-1 := 0;
  signal y : natural range 0 to G_HEIGHT-1 := 0;
  signal meter_frame, drop_beat, advance, accept : std_logic := '0';
  signal products : products_t;
  signal valid0, valid1, sof0, eol0 : std_logic := '0';
  -- sequential divider
  signal ratio : ratio_t := (others=>UNITY);
  signal div_ch : natural range 0 to 1 := 0;
  signal div_bit : natural range 0 to 9 := 9;
  signal div_rem, div_den : unsigned(47 downto 0) := (others=>'0');
  signal div_q : unsigned(9 downto 0) := (others=>'0');
begin
  advance <= not valid1 or m_axis_tready;
  s_axis_tready <= aresetn and advance when state=collect else '0';
  accept <= s_axis_tvalid and s_axis_tready;
  drop_beat <= s_axis_meter_only when s_axis_tuser='1' else meter_frame;
  m_axis_tvalid <= valid1;

  meter : process(aclk)
    variable c : rgb_t;
    variable mx, mn : natural range 0 to 255;
    variable base, lift : natural;
    variable wb : gain_vector_t;
    variable num_v, den_v : unsigned(47 downto 0);
    variable q_v : unsigned(9 downto 0);
    variable done : boolean;
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        state <= collect; sum_rgb <= (others=>0); gray_sum <= (others=>0); gray_count <= 0;
        gain_q8 <= (others=>UNITY); ratio <= (others=>UNITY);
        frame_lift <= 0; x <= 0; y <= 0; meter_frame <= '0'; div_ch <= 0;
      else
        case state is
          when collect =>
            if accept='1' then
              -- synthesis translate_off
              assert (s_axis_tuser='1')=(x=0 and y=0) report "Meter input SOF misaligned" severity failure;
              assert (s_axis_tlast='1')=(x=G_WIDTH-1) report "Meter input EOL misaligned" severity failure;
              -- synthesis translate_on
              if s_axis_tuser='1' then meter_frame <= s_axis_meter_only; end if;
              if x mod STRIDE=0 and y mod STRIDE=0 then
                c := unpack(to_integer(unsigned(s_axis_tdata)));
                for ch in c'range loop sum_rgb(ch) <= sum_rgb(ch)+c(ch); end loop;
                mx := largest(c(0),largest(c(1),c(2)));
                mn := smallest(c(0),smallest(c(1),c(2)));
                if mx <= GRAY_MAX_CH and luma(c) >= GRAY_MIN_Y and mx-mn <= GRAY_MAX_SPAN then
                  for ch in c'range loop gray_sum(ch) <= gray_sum(ch)+c(ch); end loop;
                  gray_count <= gray_count+1;
                end if;
              end if;
              if x=G_WIDTH-1 then
                x <= 0;
                if y=G_HEIGHT-1 then y <= 0; state <= average;
                else y <= y+1;
                end if;
              else x <= x+1;
              end if;
            end if;

          when average =>
            for ch in mean_rgb'range loop
              mean_rgb(ch) <= (sum_rgb(ch)+SAMPLES/2)/SAMPLES;
            end loop;
            sum_rgb <= (others=>0);
            div_ch <= 0;
            state <= div_start;

          -- ratio(ch) = floor(256 * sumG / sumX), X = R (ch 0) or B (ch 1)
          when div_start =>
            num_v := shift_left(to_unsigned(gray_sum(1),48),8);
            if div_ch=0 then den_v := to_unsigned(gray_sum(0),48);
            else den_v := to_unsigned(gray_sum(2),48);
            end if;
            done := true;
            if gray_count < MIN_GRAY or den_v = 0 then
              ratio(div_ch) <= UNITY;
            elsif num_v >= shift_left(den_v,10) then
              ratio(div_ch) <= 1023;
            else
              div_rem <= num_v; div_den <= shift_left(den_v,9);
              div_bit <= 9; div_q <= (others=>'0');
              done := false;
              state <= div_run;
            end if;
            if done then
              if div_ch=0 then div_ch <= 1; else state <= configure; end if;
            end if;

          when div_run =>
            q_v := div_q;
            if div_rem >= div_den then
              div_rem <= div_rem - div_den;
              q_v(div_bit) := '1';
            end if;
            div_q <= q_v;
            div_den <= shift_right(div_den,1);
            if div_bit=0 then
              ratio(div_ch) <= to_integer(q_v);
              if div_ch=0 then div_ch <= 1; state <= div_start;
              else state <= configure;
              end if;
            else
              div_bit <= div_bit-1;
            end if;

          when configure =>
            base := GAIN_CURVE(luma(mean_rgb));
            -- Full-strength gray-world correction, clamped to 0.70 .. 1.60
            wb(0) := clamp(ratio(0), WB_MIN, WB_MAX);
            wb(1) := UNITY;
            wb(2) := clamp(ratio(1), WB_MIN, WB_MAX);
            for ch in 0 to 2 loop
              wb(ch) := (base*wb(ch)+UNITY/2)/UNITY;
            end loop;
            lift := (UNITY-base+5)/10;
            gain_q8 <= wb; frame_lift <= lift; base_q8 <= base;
            gray_sum <= (others=>0); gray_count <= 0;
            -- synthesis translate_off
            report "Meter mean RGB " & integer'image(mean_rgb(0)) & "," & integer'image(mean_rgb(1)) & "," & integer'image(mean_rgb(2)) &
                   "  gray samples " & integer'image(gray_count) &
                   "  AWB ratio Q8 " & integer'image(ratio(0)) & "," & integer'image(ratio(1)) &
                   "  Q8 gain " & integer'image(wb(0)) & "," & integer'image(wb(1)) & "," & integer'image(wb(2)) &
                   "  shadow lift " & integer'image(lift);
            -- synthesis translate_on
            state <= collect;
        end case;
      end if;
    end if;
  end process;

  scale : process(aclk)
    variable c : rgb_t;
    variable wy, g : integer;  -- rev F
    variable sp, rc, kf : integer;  -- COLOR UPDATE (rev M)
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        valid0 <= '0'; valid1 <= '0'; sof0 <= '0'; eol0 <= '0';
        m_axis_tdata <= (others=>'0'); m_axis_tuser <= '0'; m_axis_tlast <= '0';
      elsif advance='1' then
        valid0 <= accept and not drop_beat;
        valid1 <= valid0;
        if accept='1' and drop_beat='0' then
          c := unpack(to_integer(unsigned(s_axis_tdata)));
          -- rev F: WB strength 50% at Y<=32 .. 100% at Y>=128
          wy := 48 + clamp(luma(c)-32,0,96)/2;  -- 48..96 (/96)
          -- rev M: olive/green objects (G >= R-4, G > B) with clear colour
          -- keep their own colour: WB 100% at chroma/luma <= 16/128,
          -- falling to 25% at >= 28/128. Greys, walls and skin unchanged.
          sp := largest(c(0),largest(c(1),c(2))) - smallest(c(0),smallest(c(1),c(2)));
          rc := (sp*128)/largest(luma(c),32);
          if c(1) >= c(0)-4 and c(1) > c(2) then
            kf := clamp(32-rc,4,16);
            wy := (wy*kf)/16;
          end if;
          for ch in c'range loop
            g := base_q8 + ((gain_q8(ch)-base_q8)*wy)/96;
            products(ch) <= c(ch)*g;
          end loop;
          pixel_lift <= largest(0,frame_lift-(luma(c)+4)/8);
          sof0 <= s_axis_tuser; eol0 <= s_axis_tlast;
        end if;
        if valid0='1' then
          for ch in c'range loop
            c(ch) := smallest(255,(products(ch)+128)/UNITY+pixel_lift);
          end loop;
          m_axis_tdata <= std_logic_vector(to_unsigned(pack(c),24));
          m_axis_tuser <= sof0; m_axis_tlast <= eol0;
        end if;
      end if;
    end if;
  end process;
end architecture;
