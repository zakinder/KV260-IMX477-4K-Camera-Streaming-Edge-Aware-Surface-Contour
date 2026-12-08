library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Histogram of accepted pass-three surface means. Build the next palette
-- between frames. RGB octant coverage precedes frequency, with low-bin ties.
entity surface_palette is
  generic (MAX_PIXELS : positive);
  port (clk, rst_n, sample_valid, last_pixel : in std_logic;
        sample_rgb : in std_logic_vector(23 downto 0);
        collecting, trained : out std_logic;
        write_addr, read_addr : out natural;
        write_rgb : out std_logic_vector(23 downto 0);
        readback : in std_logic_vector(31 downto 0);
        query_rgb : in std_logic_vector(23 downto 0) := (others => '0');
        separation : out natural range 0 to 255 := 0);
end entity;

architecture rtl of surface_palette is
  type phase_t is (clear_bins, collect, scan, choose, divide, program_entry,
                   commit_last, request_read, check_read, measure_spacing);
  signal phase : phase_t := clear_bins;
  type counts_t is array (0 to 63) of natural range 0 to MAX_PIXELS;
  signal counts : counts_t;
  function bits(n : positive) return positive is
    variable x : natural := n;
    variable width : positive := 1;
  begin
    while x > 1 loop width := width + 1; x := x / 2; end loop;
    return width;
  end;
  subtype total_t is unsigned(bits(MAX_PIXELS)+7 downto 0);
  type totals_t is array (0 to 2) of total_t;
  type sums_t is array (0 to 63) of totals_t;
  signal sums : sums_t;
  type palette_t is array (0 to 29) of std_logic_vector(23 downto 0);
  -- Each occupied histogram bin produces one mean inside that same bin.
  type spacing_table_t is array (0 to 63) of natural range 0 to 255;
  signal spacing_table : spacing_table_t;
  signal peer : natural range 0 to 29;
  signal closest : natural range 0 to 255;
  function bin_of(rgb : std_logic_vector(23 downto 0)) return natural is
  begin
    return 16*to_integer(unsigned(rgb(23 downto 22))) +
           4*to_integer(unsigned(rgb(15 downto 14))) + to_integer(unsigned(rgb(7 downto 6)));
  end;
  signal palette : palette_t;
  signal slot : natural range 0 to 29;
  signal idx, winner : natural range 0 to 63;
  signal best_count : natural range 0 to MAX_PIXELS;
  signal covered : std_logic_vector(7 downto 0);
  signal best_uncovered : boolean;
  signal residue : totals_t;
  signal divisor : total_t;
  signal bit_idx : natural range 0 to 7;
  signal color : std_logic_vector(23 downto 0);
  function octant(i : natural) return natural is
  begin
    return (i/32)*4 + ((i/8) mod 2)*2 + ((i/2) mod 2);
  end;
begin
  separation <= spacing_table(bin_of(query_rgb));
  collecting <= '1' when phase = collect else '0';
  write_addr <= 60-slot when phase = program_entry or phase = commit_last else 255;
  write_rgb <= palette(slot);
  read_addr <= 60-slot;
  process(clk)
    variable bin_num : natural range 0 to 63;
    variable nearest, delta, channel_delta : natural;
    variable fresh : boolean;
    variable trial : total_t;
    variable next_color : std_logic_vector(23 downto 0);
  begin
    if rising_edge(clk) then
      if rst_n = '0' then
        phase <= clear_bins; idx <= 0; slot <= 0; trained <= '0';
      else
        case phase is
          when clear_bins =>
            counts(idx) <= 0; sums(idx) <= (others => (others => '0'));
            if idx = 63 then
              idx <= 0; slot <= 0; covered <= (others => '0');
              best_count <= 0; best_uncovered <= false; phase <= collect;
            else idx <= idx+1;
            end if;
          when collect =>
            if sample_valid = '1' then
              bin_num := to_integer(unsigned(sample_rgb(23 downto 22)))*16 +
                         to_integer(unsigned(sample_rgb(15 downto 14)))*4 +
                         to_integer(unsigned(sample_rgb(7 downto 6)));
              counts(bin_num) <= counts(bin_num)+1;
              for c in 0 to 2 loop
                sums(bin_num)(c) <= sums(bin_num)(c) + unsigned(sample_rgb(8*c+7 downto 8*c));
              end loop;
              if last_pixel = '1' then phase <= scan; end if;
            end if;
          when scan =>
            fresh := covered(octant(idx)) = '0';
            if counts(idx) > 0 and ((fresh and not best_uncovered) or
               (fresh = best_uncovered and counts(idx) > best_count)) then
              winner <= idx; best_uncovered <= fresh; best_count <= counts(idx);
            end if;
            if idx = 63 then idx <= 0; phase <= choose; else idx <= idx+1; end if;
          when choose =>
            if best_count = 0 then
              -- A low-color frame fills unused lanes with an observed color.
              palette(slot) <= palette(0); phase <= program_entry;
            else
              residue <= sums(winner); divisor <= to_unsigned(best_count, divisor'length);
              covered(octant(winner)) <= '1'; counts(winner) <= 0;
              color <= (others => '0'); bit_idx <= 7; phase <= divide;
            end if;
          when divide =>
            -- Compute three 8-bit integer means in eight clocks.
            trial := shift_left(divisor, bit_idx);
            next_color := color;
            for c in 0 to 2 loop
              if residue(c) >= trial then
                residue(c) <= residue(c)-trial; next_color(8*c+bit_idx) := '1';
              end if;
            end loop;
            color <= next_color;
            if bit_idx = 0 then palette(slot) <= next_color; phase <= program_entry;
            else bit_idx <= bit_idx-1; end if;
          when program_entry =>
            best_count <= 0; best_uncovered <= false;
            if slot = 29 then phase <= commit_last;
            else slot <= slot+1; phase <= scan; end if;
          when commit_last =>
            -- Active bank sees the preceding clock's shadow values.
            slot <= 0; phase <= request_read;
          when request_read => phase <= check_read;
          when check_read =>
            -- synthesis translate_off
            assert readback = x"00" & palette(slot)
              report "Active palette mismatch, lane " & integer'image(slot+1) severity failure;
            -- synthesis translate_on
            if slot = 29 then slot <= 0; peer <= 0; closest <= 255; phase <= measure_spacing;
            else slot <= slot+1; phase <= request_read; end if;
          when measure_spacing =>
            -- Compare only distinct colors; spare engine lanes duplicate slot zero.
            delta := 0;
            for c in 0 to 2 loop
              channel_delta := abs(to_integer(unsigned(palette(slot)(8*c+7 downto 8*c))) -
                                   to_integer(unsigned(palette(peer)(8*c+7 downto 8*c))));
              if channel_delta > delta then delta := channel_delta; end if;
            end loop;
            nearest := closest;
            if delta > 0 and delta < nearest then nearest := delta; end if;
            if peer = 29 then
              spacing_table(bin_of(palette(slot))) <= nearest;
              closest <= 255; peer <= 0;
              if slot = 29 then trained <= '1'; phase <= clear_bins;
              else slot <= slot+1; end if;
            else closest <= nearest; peer <= peer+1; end if;
        end case;
      end if;
    end if;
  end process;
end;
