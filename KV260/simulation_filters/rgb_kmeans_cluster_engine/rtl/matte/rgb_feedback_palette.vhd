library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

-- Frame-delayed sampled Lloyd update, using the actual quantizer winner.
-- The pixel path never waits for the read port, divider or palette writes.
entity rgb_feedback_palette is
    generic (WIDTH, HEIGHT : positive);
    port (clk, rst_n : in std_logic;
          query, clustered : in channel; winner : in slot_t;
          read_grant : in boolean; lut_readback : in std_logic_vector(31 downto 0);
          read_address, write_address : out natural;
          write_data : out std_logic_vector(23 downto 0));
end entity;

architecture rtl of rgb_feedback_palette is
    constant MAX_SAMPLES : positive := (WIDTH*HEIGHT+15)/16;
    subtype accum is natural range 0 to MAX_SAMPLES*255;
    type sums_t is array (slot_t, 0 to 2) of accum;
    type counts_t is array (slot_t) of natural range 0 to MAX_SAMPLES;
    type delay_t is array (0 to 3) of rgb8;
    type residual_t is array (0 to 2) of accum;
    type state_t is (idle, scan, load, divide, publish);
    signal delayed : delay_t;
    signal sums, snapshot : sums_t;
    signal counts, population : counts_t;
    signal phase : natural range 0 to 15;
    signal state : state_t;
    signal slot, return_slot : slot_t;
    signal issued_all, awaiting : boolean;
    signal incumbent : palette_t;
    signal residual : residual_t;
    signal quotient : rgb8;
    signal bit_pos : natural range 0 to 7;
begin
    read_address <= 61-slot when state=scan and not issued_all else 255;
    write_address <= 61-slot when state=publish else 255;
    process(all)
        variable next_color : rgb8;
    begin
        for k in next_color'range loop
            next_color(k) := maximum(incumbent(slot)(k)-12,
                             minimum(incumbent(slot)(k)+12,quotient(k)));
        end loop;
        write_data <= pack(next_color);
    end process;

    process(clk)
        variable rgb_out, target : rgb8;
        variable sample : boolean;
        variable trial : natural;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                state <= idle; slot <= 1; phase <= 0; awaiting <= false; issued_all <= false;
                sums <= (others => (others => 0)); counts <= (others => 0);
                incumbent <= SEEDS; quotient <= (others => 0);
            else
                if query.valid='1' then
                    delayed(0) <= unpack(query.red(9 downto 2) & query.green(9 downto 2) & query.blue(9 downto 2));
                end if;
                delayed(1 to 3) <= delayed(0 to 2);
                if clustered.valid='1' then
                    sample := phase=0;
                    phase <= (phase+1) mod 16;
                    if sample then
                        rgb_out := unpack(clustered.red(9 downto 2) & clustered.green(9 downto 2) & clustered.blue(9 downto 2));
                        for k in target'range loop
                            target(k) := (3*delayed(3)(k)+rgb_out(k)+2)/4;
                        end loop;
                    end if;
                    if clustered.eof='1' then
                        if state=idle then
                            snapshot <= sums; population <= counts;
                            if sample then
                                population(winner) <= counts(winner)+1;
                                for k in target'range loop snapshot(winner,k) <= sums(winner,k)+target(k); end loop;
                            end if;
                            slot <= 1; issued_all <= false; state <= scan;
                        end if;
                        phase <= 0; sums <= (others => (others => 0)); counts <= (others => 0);
                    elsif sample then
                        counts(winner) <= counts(winner)+1;
                        for k in target'range loop sums(winner,k) <= sums(winner,k)+target(k); end loop;
                    end if;
                end if;
                awaiting <= false;
                case state is
                    when idle => null;
                    when scan =>
                        -- A pending bank may activate on this edge. Restart the
                        -- short scan so all thirty readbacks have the same epoch.
                        if query.valid='1' and query.sof='1' then
                            slot <= 1; issued_all <= false;
                        else
                            if awaiting then
                                incumbent(return_slot) <= unpack(lut_readback(23 downto 0));
                                if return_slot=30 then slot <= 1; state <= load; end if;
                            end if;
                            if not issued_all and read_grant then
                                return_slot <= slot; awaiting <= true;
                                if slot=30 then issued_all <= true; else slot <= slot+1; end if;
                            end if;
                        end if;
                    when load =>
                        if population(slot)<4 then
                            quotient <= incumbent(slot); state <= publish;
                        else
                            for k in quotient'range loop residual(k) <= snapshot(slot,k); end loop;
                            quotient <= (others => 0); bit_pos <= 7; state <= divide;
                        end if;
                    when divide =>
                        trial := population(slot)*2**bit_pos;
                        for k in quotient'range loop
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
