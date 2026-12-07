library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;

entity tb_rgb_kmeans_cluster is end;
architecture smoke of tb_rgb_kmeans_cluster is
    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal src : channel := ('0','0','0','0',0,0,(others=>'0'),(others=>'0'),(others=>'0'));
    signal dst : channel;
begin
    clk <= not clk after 5 ns;
    dut : entity work.rgb_kmeans_cluster_engine
        port map (clk, rst_n, src, 0, x"000000", open, 0, 0, dst);
    process
        variable seen : natural := 0;
    begin
        wait for 50 ns;
        rst_n <= '1';
        wait until falling_edge(clk);
        src <= ('1','1','1','1',0,0,"0011000000","0010000000","0001000000");
        wait until falling_edge(clk);
        src.valid <= '0';
        src.sof <= '0';
        src.eol <= '0';
        src.eof <= '0';
        for i in 1 to 80 loop
            wait until falling_edge(clk);
            if dst.valid = '1' then
                seen := seen + 1;
                assert dst.sof = '1' and dst.eol = '1' and dst.eof = '1'
                    report "Frame markers misaligned" severity failure;
            end if;
        end loop;
        assert seen = 1 report "Expected one output pixel" severity failure;
        report "Stream smoke test passed";
        wait;
    end process;
end;
