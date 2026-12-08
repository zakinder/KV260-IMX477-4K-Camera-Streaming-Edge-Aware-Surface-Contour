library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;

entity axis_surface_cluster is
  generic (G_WIDTH, G_HEIGHT : positive; G_EXACT_FILL : boolean := true);
  port (clk, rst_n : in std_logic;
        active_height : in std_logic_vector(15 downto 0);
        surface_mean, s_data : in std_logic_vector(23 downto 0);
        s_valid, s_sof, s_eol : in std_logic;
        s_ready : out std_logic;
        m_data : out std_logic_vector(23 downto 0);
        m_valid, m_sof, m_eol : out std_logic;
        m_ready : in std_logic; s_interior : in boolean := false);
end;

architecture rtl of axis_surface_cluster is
  -- Reserve a FIFO slot when a pixel enters the free-running cluster pipeline.
  constant DEPTH : positive := 64;
  type fifo_t is array (0 to DEPTH-1) of std_logic_vector(25 downto 0);
  signal fifo : fifo_t;
  type surface_fifo_t is array (0 to DEPTH-1) of std_logic_vector(23 downto 0);
  signal interior : boolean_vector(0 to DEPTH-1);
  signal winner_rgb : std_logic_vector(23 downto 0);
  signal separation : natural range 0 to 255;
  signal surfaces : surface_fifo_t;
  type confidence_fifo_t is array (0 to DEPTH-1) of natural range 0 to 2;
  signal confidence : confidence_fifo_t;
  signal previous_rgb : std_logic_vector(23 downto 0);
  signal previous_valid : std_logic := '0';
  function distance(a,b : std_logic_vector(23 downto 0)) return natural is
    variable d, m : integer := 0;
  begin
    for k in 0 to 2 loop
      d := abs(to_integer(unsigned(a(8*k+7 downto 8*k))) - to_integer(unsigned(b(8*k+7 downto 8*k))));
      if d > m then m := d; end if;
    end loop;
    return m;
  end function;
  signal input_slot : natural range 0 to DEPTH-1 := 0;

  -- Pull each surface channel gently toward the winner. Limit the pull
  -- across large palette gaps and round symmetrically in both directions.
  function guide(surface, centroid : std_logic_vector(7 downto 0); strength : natural) return std_logic_vector is
    variable base, delta, step : integer;
  begin
    base := to_integer(unsigned(surface));
    delta := to_integer(unsigned(centroid)) - base;
    if strength = 0 then step := 0;
    elsif strength = 2 then
      if delta > 12 then step := 6;
      elsif delta < -12 then step := -6;
      else step := delta / 2; end if;
    elsif delta >= 20 then step := 3;
    elsif delta <= -20 then step := -3;
    elsif delta < 0 then step := -((4-delta)/8);
    else step := (4+delta)/8;
    end if;
    return std_logic_vector(to_unsigned(base+step,8));
  end function;
  signal head, tail : natural range 0 to DEPTH-1 := 0;
  signal reserved, filled : natural range 0 to DEPTH := 0;
  signal line : natural range 0 to G_HEIGHT-1 := 0;
  signal accept, pop, push, last_pixel, collecting, trained : std_logic;

  signal src : channel := CHANNEL_ZERO;
  signal dst : channel;
  signal wa, ra : natural;
  signal wd : std_logic_vector(23 downto 0);
  signal rd : std_logic_vector(31 downto 0);
begin
  s_ready <= '1' when rst_n='1' and collecting='1' and reserved < DEPTH else '0';
  accept <= s_valid and s_ready;
  last_pixel <= '1' when s_eol='1' and line+1=to_integer(unsigned(active_height)) else '0';

  winner_rgb <= dst.red(9 downto 2) & dst.green(9 downto 2) & dst.blue(9 downto 2);
  builder : entity work.surface_palette
    generic map (MAX_PIXELS => G_WIDTH*G_HEIGHT)
    port map (clk, rst_n, accept, last_pixel, surface_mean, collecting, trained, wa, ra, wd, rd, winner_rgb, separation);
  src.valid <= accept and trained;
  src.sof <= s_sof and src.valid; src.eol <= s_eol and src.valid;
  src.eof <= last_pixel and src.valid;
  src.red <= s_data(23 downto 16) & "00"; src.green <= s_data(15 downto 8) & "00";
  src.blue <= s_data(7 downto 0) & "00";
  engine : entity work.rgb_kmeans_cluster_engine
    port map (clk, rst_n, src, 16, wd, rd, wa, ra, dst);

  -- The first frame passes through while training. The 64-clock bin clear
  -- after reset also flushes stale valid bits from the cluster engine.
  push <= accept when trained='0' else dst.valid;
  m_valid <= '1' when filled > 0 else '0';
  m_sof <= fifo(head)(25); m_eol <= fifo(head)(24); m_data <= fifo(head)(23 downto 0);
  pop <= m_valid and m_ready;

  process(clk)
    variable winner : std_logic_vector(23 downto 0);
    variable strength : natural range 0 to 2;
  begin
    if rising_edge(clk) then
      if rst_n='0' then input_slot <= 0; head <= 0; tail <= 0; filled <= 0; reserved <= 0; line <= 0; previous_valid <= '0';
      else
        if accept='1' and s_eol='1' then
          if last_pixel='1' then line <= 0; else line <= line+1; end if;
        end if;
        if accept='1' then
          interior(input_slot) <= s_interior;
          surfaces(input_slot) <= s_data;
          -- Current-frame evidence: reject strong local transitions.
          strength := 1;
          if distance(s_data,surface_mean) > 12 then strength := 0;
          elsif distance(s_data,surface_mean) <= 4 then strength := 2; end if;
          if previous_valid='1' and s_sof='0' then
            if distance(s_data,previous_rgb) > 12 then strength := 0; end if;
          end if;
          confidence(input_slot) <= strength;
          previous_rgb <= s_data;
          previous_valid <= not s_eol;
          input_slot <= (input_slot+1) mod DEPTH;
        end if;
        if push='1' then
          if trained='0' then
            fifo(tail) <= s_sof & s_eol & s_data;
          else
            winner := winner_rgb;
            strength := confidence(tail);
            -- Reject a distant previous-frame palette after scene changes.
            if distance(surfaces(tail),winner) > 32 then strength := 0; end if;
            if G_EXACT_FILL and not interior(tail) then strength := 0; end if;
            -- Triangle inequality: every distinct competitor is at least
            -- separation - distance away in the max-channel metric.
            if G_EXACT_FILL and strength = 2 and interior(tail) and
               2*distance(surfaces(tail),winner)+8 <= separation then
              fifo(tail) <= dst.sof & dst.eol & winner;
            else
              fifo(tail) <= dst.sof & dst.eol &
              guide(surfaces(tail)(23 downto 16), dst.red(9 downto 2), strength) &
              guide(surfaces(tail)(15 downto 8), dst.green(9 downto 2), strength) &
              guide(surfaces(tail)(7 downto 0), dst.blue(9 downto 2), strength);
            end if;
          end if;
          tail <= (tail+1) mod DEPTH;
        end if;
        if pop='1' then head <= (head+1) mod DEPTH; end if;
        if push='1' and pop='0' then filled <= filled+1;
        elsif push='0' and pop='1' then filled <= filled-1; end if;
        if accept='1' and pop='0' then reserved <= reserved+1;
        elsif accept='0' and pop='1' then reserved <= reserved-1; end if;
      end if;
    end if;
  end process;
end;
