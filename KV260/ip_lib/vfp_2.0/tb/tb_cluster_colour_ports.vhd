library ieee;
use ieee.std_logic_1164.all;
use work.vpf_records.all;

-- Scalar ports allow the SV image driver to exercise the same VHDL record
-- adapter as the five clustering variants in a mixed-language simulator.
entity tb_cluster_colour_ports is
    port (
        clk, rst_n, valid_i, sof_i, eol_i, eof_i : in std_logic;
        rgb_i : in std_logic_vector(29 downto 0);
        x_i, y_i : in integer;
        valid_o, sof_o, eol_o, eof_o : out std_logic;
        rgb_o : out std_logic_vector(29 downto 0);
        cluster_valid, cluster_sof, cluster_eol, cluster_eof : out std_logic;
        cluster_rgb : out std_logic_vector(23 downto 0);
        x_o, y_o : out integer
    );
end entity;
architecture sim of tb_cluster_colour_ports is
    signal source, balanced, clustered : channel;
begin
    source <= (red => rgb_i(29 downto 20), green => rgb_i(19 downto 10),
               blue => rgb_i(9 downto 0), valid => valid_i, sof => sof_i,
               eol => eol_i, eof => eof_i, xcnt => x_i, ycnt => y_i);
    dut : entity work.cluster_colour_balance
        port map (clk => clk, rst_l => rst_n, iRgb => source, oRgb => balanced);
    bank : entity work.color_k1_clustering
        port map (clk => clk, rst_l => rst_n, iRgb => source, oRgb => clustered);
    cluster_valid <= clustered.valid;
    cluster_sof <= clustered.sof;
    cluster_eol <= clustered.eol;
    cluster_eof <= clustered.eof;
    cluster_rgb <= clustered.red(9 downto 2) & clustered.green(9 downto 2)
                   & clustered.blue(9 downto 2);
    rgb_o <= balanced.red & balanced.green & balanced.blue;
    valid_o <= balanced.valid;
    sof_o <= balanced.sof;
    eol_o <= balanced.eol;
    eof_o <= balanced.eof;
    x_o <= balanced.xcnt;
    y_o <= balanced.ycnt;
end architecture;
