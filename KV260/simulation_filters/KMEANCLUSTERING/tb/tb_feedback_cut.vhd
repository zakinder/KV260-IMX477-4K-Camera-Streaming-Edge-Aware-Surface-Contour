library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.rgb_cluster_pkg.all;

entity tb_feedback_cut is end;
architecture test of tb_feedback_cut is
    constant anchor : rgb_k_range(0 to 30) := (1=>(100,100,100), others=>(0,0,0));
    signal clk,rst,ready,valid_sink,test_passed : std_logic:='0';
    signal src,dst : channel:=CHANNEL_ZERO;
    signal slot : natural;
    signal word : std_logic_vector(23 downto 0);
begin
    clk<=not clk after 5 ns;
    dut:entity work.top_palette_feedback
        generic map(W=>1,H=>1,K=>1,CARTOON=>false,PROFILE=>anchor,RESIZE=>true)
        port map(clk,rst,src,ready,dst,valid_sink,slot,word);
    process
        variable p : channel;
        variable sample,expected_out,expected_write : natural;
    begin
        wait for 30 ns;rst<='1';
        for f in 1 to 3 loop
            case f is
                when 1 => sample:=116;expected_out:=100;expected_write:=101;
                when 2 => sample:=230;expected_out:=101;expected_write:=100;
                when others => sample:=100;expected_out:=100;expected_write:=100;
            end case;
            p:=CHANNEL_ZERO;p.valid:='1';p.sof:='1';p.eof:='1';p.eol:='1';
            p.red:=std_logic_vector(to_unsigned(sample*4,10));p.green:=p.red;p.blue:=p.red;
            src<=p;
            loop wait until rising_edge(clk);exit when ready='1';end loop;
            src<=CHANNEL_ZERO;
            wait until dst.valid='1';
            valid_sink<='1';wait until rising_edge(clk);
            assert to_integer(unsigned(dst.red))=4*expected_out severity failure;
            valid_sink<='0';
            loop wait until rising_edge(clk);exit when slot=1;end loop;
            assert word=std_logic_vector(to_unsigned(expected_write*16#010101#,24))
                report "Scene cut, slow update or deadband failed" severity failure;
        end loop;
        report "PASS one-pixel frames: update, cut reset, deadband";
        test_passed<='1';wait for 0 ns;finish;
    end process;
    process begin wait for 1 ms;assert false report "Timeout" severity failure;end process;
end;
