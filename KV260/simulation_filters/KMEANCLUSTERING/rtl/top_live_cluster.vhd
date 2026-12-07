library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;

entity top_live_cluster is
    port (
        clk, rst_n : in std_logic;
        source : in channel;
        color_family : in natural range 0 to 7;
        centroid_lut_in : in std_logic_vector(23 downto 0);
        k_ind_w, k_ind_r : in natural;
        centroid_lut_out : out std_logic_vector(31 downto 0);
        result : out channel
    );
end entity;

architecture rtl of top_live_cluster is
begin
    quantizer : entity work.rgb_live_cluster
        port map (clk => clk, rst_n => rst_n, source => source,
                  color_family => color_family, centroid_lut_in => centroid_lut_in,
                  k_ind_w => k_ind_w, k_ind_r => k_ind_r,
                  centroid_lut_out => centroid_lut_out, result => result);
end architecture;
