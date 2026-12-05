
----------------------------------------------------------------------------------
-- RGB CLUSTER CORE
-- Computes Euclidean distance between streaming pixel and centroid:
-- sqrt( (R - kR)^2 + (G - kG)^2 + (B - kB)^2 )
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;

entity rgb_cluster_core is
    generic ( data_width : integer := 8 );
    port (
        clk                          : in std_logic;
        rst_n                        : in std_logic;
        rgb_streaming_pixels         : in channel;
        k_lut_rgb_max_mid_min_indexs : in int_rgb;
        euclidean_distance_threshold : out integer
    );
end rgb_cluster_core;

architecture arch of rgb_cluster_core is
    signal euclidean_distance_rgb_pixels : s_pixel := (
        red_input_stream   => 0,
        green_input_stream => 0,
        blue_input_stream  => 0,
        red_diff           => 0,
        green_diff         => 0,
        blue_diff          => 0,
        red_diff_sqr       => 0,
        green_diff_sqr     => 0,
        blue_diff_sqr      => 0,
        summed_per_rgb_differences_squared_pixel_channels => 0,
        sum                => (others => '0'),
        radicand           => (others => '0'),
        root_out           => (others => '0'),
        square_root_out    => 0
    );

    function nonnegative(value_i : integer) return natural is
    begin
        if value_i < 0 then
            return 0;
        else
            return natural(value_i);
        end if;
    end function;
begin

    ------------------------------------------------------------------------------
    -- Pipelined Euclidean-distance front end.
    -- Reset values are explicit because GHDL bound checks fail if uninitialized
    -- integer record fields are converted with to_unsigned during the first clocks.
    ------------------------------------------------------------------------------
    distance_pipeline_proc : process (clk)
        variable sum_squares_v : integer;
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                euclidean_distance_rgb_pixels.red_input_stream   <= 0;
                euclidean_distance_rgb_pixels.green_input_stream <= 0;
                euclidean_distance_rgb_pixels.blue_input_stream  <= 0;
                euclidean_distance_rgb_pixels.red_diff           <= 0;
                euclidean_distance_rgb_pixels.green_diff         <= 0;
                euclidean_distance_rgb_pixels.blue_diff          <= 0;
                euclidean_distance_rgb_pixels.red_diff_sqr       <= 0;
                euclidean_distance_rgb_pixels.green_diff_sqr     <= 0;
                euclidean_distance_rgb_pixels.blue_diff_sqr      <= 0;
                euclidean_distance_rgb_pixels.summed_per_rgb_differences_squared_pixel_channels <= 0;
                euclidean_distance_rgb_pixels.sum                <= (others => '0');
                euclidean_distance_rgb_pixels.radicand           <= (others => '0');
                euclidean_distance_rgb_pixels.square_root_out    <= 0;
                euclidean_distance_threshold                     <= 0;
            else
                -- Stage 0: capture 8 MSBs from 10-bit RGB channels.
                euclidean_distance_rgb_pixels.red_input_stream   <= to_integer(unsigned(rgb_streaming_pixels.red(9 downto 2)));
                euclidean_distance_rgb_pixels.green_input_stream <= to_integer(unsigned(rgb_streaming_pixels.green(9 downto 2)));
                euclidean_distance_rgb_pixels.blue_input_stream  <= to_integer(unsigned(rgb_streaming_pixels.blue(9 downto 2)));

                -- Stage 1: absolute channel difference.
                euclidean_distance_rgb_pixels.red_diff   <= abs(k_lut_rgb_max_mid_min_indexs.red   - euclidean_distance_rgb_pixels.red_input_stream);
                euclidean_distance_rgb_pixels.green_diff <= abs(k_lut_rgb_max_mid_min_indexs.green - euclidean_distance_rgb_pixels.green_input_stream);
                euclidean_distance_rgb_pixels.blue_diff  <= abs(k_lut_rgb_max_mid_min_indexs.blue  - euclidean_distance_rgb_pixels.blue_input_stream);

                -- Stage 2: square differences.
                euclidean_distance_rgb_pixels.red_diff_sqr   <= euclidean_distance_rgb_pixels.red_diff   * euclidean_distance_rgb_pixels.red_diff;
                euclidean_distance_rgb_pixels.green_diff_sqr <= euclidean_distance_rgb_pixels.green_diff * euclidean_distance_rgb_pixels.green_diff;
                euclidean_distance_rgb_pixels.blue_diff_sqr  <= euclidean_distance_rgb_pixels.blue_diff  * euclidean_distance_rgb_pixels.blue_diff;

                -- Stage 3: sum and convert to 32-bit radicand input.
                sum_squares_v := euclidean_distance_rgb_pixels.red_diff_sqr +
                                 euclidean_distance_rgb_pixels.green_diff_sqr +
                                 euclidean_distance_rgb_pixels.blue_diff_sqr;
                euclidean_distance_rgb_pixels.summed_per_rgb_differences_squared_pixel_channels <= sum_squares_v;
                euclidean_distance_rgb_pixels.sum <= std_logic_vector(to_unsigned(nonnegative(sum_squares_v), 32));

                -- Stage 4: register radicand into sqrt pipeline.
                euclidean_distance_rgb_pixels.radicand <= euclidean_distance_rgb_pixels.sum;

                -- Stage 5/6: capture sqrt result and expose integer threshold.
                euclidean_distance_rgb_pixels.square_root_out <= to_integer(unsigned(euclidean_distance_rgb_pixels.root_out));
                euclidean_distance_threshold <= euclidean_distance_rgb_pixels.square_root_out;
            end if;
        end if;
    end process distance_pipeline_proc;

    square_root_inst : entity work.square_root
        generic map ( data_width => 32 )
        port map (
            clk         => clk,
            rst_n       => rst_n,
            radicand_in => euclidean_distance_rgb_pixels.radicand,
            root_out    => euclidean_distance_rgb_pixels.root_out
        );

end architecture;
