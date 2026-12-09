library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;
use work.rgb_live_neutral_pkg.all;

entity rgb_live_palette is
    generic (WIDTH, HEIGHT : positive; TRAIN_FIXED_BINS : boolean := true);
    port (clk, rst_n : in std_logic; source : in channel;
          styled : out channel; color_family : out natural range 0 to 7;
          k_ind_w : out natural; centroid_lut_in : out std_logic_vector(23 downto 0));
end entity;

architecture rtl of rgb_live_palette is
    signal raw_rgb, portrait_raw : rgb8;
    signal portrait_context : light_context;
    signal portrait : channel;
    signal portrait_family : natural range 0 to 7;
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
begin
    raw_rgb <= unpack(source.red(9 downto 2) & source.green(9 downto 2) & source.blue(9 downto 2));
    context_grade : entity work.rgb_live_portrait_grade
        generic map (WIDTH => WIDTH)
        port map (clk => clk, rst_n => rst_n, base => source, raw => raw_rgb,
                  result => portrait, aligned_raw => portrait_raw, result_family => portrait_family,
                  aligned_context => portrait_context);

    highlights : entity work.rgb_live_highlights
        generic map (WIDTH => WIDTH, LIGHT_NEUTRALS => not TRAIN_FIXED_BINS)
        port map (clk => clk, rst_n => rst_n, base => portrait, raw_rgb => portrait_raw,
                  base_family => portrait_family, field => portrait_context, styled => styled, style_family => color_family);
    trainer : if TRAIN_FIXED_BINS generate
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
                if portrait.valid='1' then
                    sample := phase=0;
                    phase <= (phase+1) mod 16;
                    if sample then
                        c := unpack(portrait.red(9 downto 2) & portrait.green(9 downto 2) & portrait.blue(9 downto 2));
                        i := training_slot(c,portrait_family);
                    end if;
                    if portrait.eof='1' then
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
    end generate;
    no_trainer : if not TRAIN_FIXED_BINS generate
        k_ind_w <= 255; centroid_lut_in <= (others => '0');
    end generate;
end architecture;
