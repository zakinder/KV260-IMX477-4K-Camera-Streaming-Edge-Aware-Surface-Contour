library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

entity rgb_live_palette is
    generic (WIDTH, HEIGHT : positive);
    port (clk, rst_n : in std_logic; source : in channel;
          styled : out channel; color_family : out natural range 0 to 7;
          k_ind_w : out natural; centroid_lut_in : out std_logic_vector(23 downto 0));
end entity;

architecture rtl of rgb_live_palette is
    type line_t is array (0 to WIDTH-1) of rgb8;
    signal line : line_t;
    signal left : rgb8;
    signal pixel : channel;
    signal raw_rgb, center, west, north, training_rgb : rgb8;
    signal west_valid, north_valid : boolean;
    signal resolved_family : natural range 0 to 7;
    signal rendered : channel;
    signal pixel_family : natural range 0 to 7;
    constant MAX_SAMPLES : positive := (WIDTH*HEIGHT+15)/16;
    subtype accum is natural range 0 to MAX_SAMPLES*255;
    type sums_t is array (slot_t,0 to 2) of accum;
    type counts_t is array (slot_t) of natural range 0 to MAX_SAMPLES;
    signal sums, snapshot : sums_t;
    signal counts, population : counts_t;
    signal phase : natural range 0 to 15;
    signal slot : slot_t;
    signal bit_pos : natural range 0 to 7;
    type accum_rgb is array (0 to 2) of accum;
    signal residual : accum_rgb;
    signal quotient : rgb8;
    type state_t is (idle, load, divide, publish);
    signal state : state_t;
    function close_color(a,b : rgb8) return boolean is
    begin
        for k in 0 to 2 loop
            if a(k)>b(k)+22 or b(k)>a(k)+22 then return false; end if;
        end loop;
        return true;
    end;
begin
    -- Edge-stopped recursive average. Boundary gates invalidate line/left
    -- history at SOF/EOL, including when valid has arbitrary bubbles.
    process(clk)
        variable c,v,h,m : rgb8;
        variable x : natural range 0 to WIDTH-1;
        variable f : natural range 0 to 7;
    begin
        if rising_edge(clk) then
            pixel <= CHANNEL_ZERO;
            if rst_n = '1' and source.valid = '1' then
                x := source.xcnt;
                c := unpack(source.red(9 downto 2) & source.green(9 downto 2) & source.blue(9 downto 2));
                raw_rgb <= c;
                v := c; h := c;
                if source.ycnt > 0 and close_color(c,line(x)) then v := line(x); end if;
                if x > 0 and close_color(c,left) then h := left; end if;
                for k in 0 to 2 loop m(k) := (2*c(k)+7*v(k)+7*h(k)+8)/16; end loop;
                line(x) <= m; left <= m;
                center <= m;
                west <= left; north <= line(x);
                west_valid <= x>0; north_valid <= source.ycnt>0;
                f := family(m); training_rgb <= grade(m,f);
                pixel <= source;
                pixel_family <= f;
            end if;
        end if;
    end process;
    confidence : entity work.rgb_live_skin_confidence
        generic map (WIDTH => WIDTH, HEIGHT => HEIGHT)
        port map (clk, rst_n, pixel, raw_rgb, center, west, north,
                  west_valid, north_valid, pixel_family, resolved_family);

    process(all)
        variable c : rgb8;
    begin
        c := training_rgb;
        if resolved_family /= pixel_family then c := grade(center,resolved_family); end if;
        rendered <= pixel;
        rendered.red <= std_logic_vector(to_unsigned(4*c(0),10));
        rendered.green <= std_logic_vector(to_unsigned(4*c(1),10));
        rendered.blue <= std_logic_vector(to_unsigned(4*c(2),10));
    end process;

    highlights : entity work.rgb_live_highlights
        generic map (WIDTH => WIDTH)
        port map (clk => clk, rst_n => rst_n, base => rendered, raw_rgb => raw_rgb,
                  base_family => resolved_family, styled => styled, style_family => color_family);
    k_ind_w <= 61-slot when state=publish else 255;
    centroid_lut_in <= pack(quotient);

    -- One sample per sixteen valid pixels. Snapshot counts at EOF; calculate
    -- three eight-bit means in parallel, one quotient bit per clock off-path.
    process(clk)
        variable c : rgb8;
        variable i : slot_t;
        variable trial : natural;
        variable sample : boolean;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                state <= idle; slot <= 1; phase <= 0;
                counts <= (others => 0); sums <= (others => (others => 0));
                quotient <= (others => 0);
            else
                if pixel.valid='1' then
                    sample := phase=0;
                    phase <= (phase+1) mod 16;
                    if sample then
                        c := training_rgb;
                        i := training_slot(c,pixel_family);
                    end if;
                    if pixel.eof='1' then
                        if state=idle then
                            population <= counts; snapshot <= sums;
                            if sample then
                                population(i) <= counts(i)+1;
                                for k in 0 to 2 loop snapshot(i,k) <= sums(i,k)+c(k); end loop;
                            end if;
                            slot <= 1; state <= load;
                        end if;
                        counts <= (others => 0); sums <= (others => (others => 0)); phase <= 0;
                    elsif sample then
                        counts(i) <= counts(i)+1;
                        for k in 0 to 2 loop sums(i,k) <= sums(i,k)+c(k); end loop;
                    end if;
                end if;
                case state is
                    when idle => null;
                    when load =>
                        if population(slot)<4 then
                            quotient <= SEEDS(slot); state <= publish;
                        else
                            quotient <= (others => 0); bit_pos <= 7; state <= divide;
                            for k in 0 to 2 loop residual(k) <= snapshot(slot,k); end loop;
                        end if;
                    when divide =>
                        trial := population(slot)*2**bit_pos;
                        for k in 0 to 2 loop
                            if residual(k)>=trial then
                                residual(k) <= residual(k)-trial;
                                quotient(k) <= quotient(k)+2**bit_pos;
                            end if;
                        end loop;
                        if bit_pos=0 then state <= publish; else bit_pos <= bit_pos-1; end if;
                    when publish =>
                        if slot=30 then state <= idle; else slot <= slot+1; state <= load; end if;
                end case;
            end if;
        end if;
    end process;
end architecture;
