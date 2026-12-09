library ieee;
use ieee.std_logic_1164.all;
use std.env.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

-- Three packed scanlines. A host read occupies the LUT port across the
-- first EOF. The EOF pixel is a training sample and changes the expected mean.
entity tb_feedback_palette is end entity;
architecture test of tb_feedback_palette is
    constant WIDTH : positive := 257;
    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal q, result : channel := CHANNEL_ZERO;
    signal winner : slot_t;
    signal probe, rd, wr : natural;
    signal readback : std_logic_vector(31 downto 0);
    signal data : std_logic_vector(23 downto 0);
    signal host : boolean := false;
    signal seen : natural := 0;
    function shifted(delta : integer) return rgb8 is
        variable c : rgb8;
    begin
        for k in c'range loop c(k) := SEEDS(1)(k)+delta; end loop;
        return c;
    end;
begin
    clk <= not clk after 5 ns;
    rd <= 59 when host else probe;
    cluster : entity work.rgb_live_cluster
        port map (clk, rst_n, q, 0, data, wr, rd, readback, result, winner);
    trainer : entity work.rgb_feedback_palette
        generic map (WIDTH, 1)
        port map (clk, rst_n, q, result, winner, not host, readback, probe, wr, data);
    monitor : process
        variable expected : rgb8;
        variable frame : natural;
    begin
        wait until falling_edge(clk);
        if result.valid='1' then
            frame := seen/WIDTH;
            if frame<2 then expected := SEEDS(1); else expected := shifted(8); end if;
            assert winner=1 and pack(expected)=result.red(9 downto 2) &
                result.green(9 downto 2) & result.blue(9 downto 2)
                report "Incorrect winner or palette changed inside frame" severity failure;
            seen <= seen+1;
        end if;
    end process;
    stimulus : process
        variable pixel : channel;
        variable word : std_logic_vector(23 downto 0);
    begin
        wait until falling_edge(clk); rst_n <= '1';
        for frame in 0 to 2 loop
            for x in 0 to WIDTH-1 loop
                host <= frame=1 and (x<50 or x mod 4=0);
                if frame=1 and x mod 5=2 then
                    q <= CHANNEL_ZERO; wait until falling_edge(clk);
                end if;
                pixel := CHANNEL_ZERO; pixel.valid := '1'; pixel.xcnt := x;
                if x=0 then pixel.sof := '1'; end if;
                if x=WIDTH-1 then
                    pixel.eol := '1'; pixel.eof := '1'; word := pack(shifted(-13));
                else
                    word := pack(shifted(13));
                end if;
                pixel.red := word(23 downto 16) & "00";
                pixel.green := word(15 downto 8) & "00";
                pixel.blue := word(7 downto 0) & "00";
                q <= pixel; wait until falling_edge(clk);
                if host then assert readback=x"00" & pack(SEEDS(2)) severity failure; end if;
            end loop;
        end loop;
        q <= CHANNEL_ZERO;
        for i in 1 to 8 loop wait until falling_edge(clk); end loop;
        assert seen=3*WIDTH severity failure;
        report "FEEDBACK_PALETTE_PASS"; finish;
    end process;
end architecture;
