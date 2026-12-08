library ieee;
use ieee.std_logic_1164.all;

package cartoon_presets is
    function preset_colors(filter_id : positive) return positive;
end package;

package body cartoon_presets is
    function preset_colors(filter_id : positive) return positive is
    begin
        case filter_id is
            when 1 | 2 => return 24;
            when 3     => return 9;
            when 4     => return 16;
            when others =>
                assert false report "Unknown cartoon filter ID" severity failure;
                return 24;
        end case;
    end function;
end package body;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.cartoon_presets.all;

entity top_rgb_processing is
    generic (
        FILTER_ID         : positive range 1 to 4 := 1;
        FRAME_WIDTH       : positive := 2048;
        FRAME_HEIGHT      : positive := 1152;
        COLORS            : positive range 1 to 30 := preset_colors(FILTER_ID);
        ITERATIONS        : positive := 5;
        G_INCLUDE_SURFACE : boolean := FILTER_ID = 4;
        G_SURFACE_PORTRAIT : boolean := false;
        G_SURFACE_LEGACY_PORTRAIT : boolean := false
    );
    port (
        clk                  : in  std_logic;
        rst_n                : in  std_logic;
        rgb_streaming_pixels : in  channel;
        frame_input_ready    : out std_logic;
        pixel_out_rgb        : out channel;
        frame_output_ready   : in  std_logic := '1';

        -- In a build with the surface core, select it at SOF. With use_surface
        -- low, the wrapper passes external RGB. Hold the choice across a stalled SOF.
        use_surface          : in  std_logic := '1';

        -- In frame-learning mode selector 0 self-seeds, 1 uses a complete host
        -- seed bank. Finish writes before the external SOF handshake.
        centroid_lut_select  : in  natural := 0;
        centroid_lut_in      : in  std_logic_vector(23 downto 0) := (others => '0');
        k_ind_w              : in  natural := 0;
        k_ind_r              : in  natural := 0;
        centroid_lut_out     : out std_logic_vector(31 downto 0)
    );
end entity;

architecture rtl of top_rgb_processing is
    signal cluster_in    : channel;
    signal cluster_ready : std_logic;
    signal config_strobe : std_logic;
begin
    direct_build : if not G_INCLUDE_SURFACE generate
        cluster_in <= rgb_streaming_pixels;
        config_strobe <= '0'; -- The engine sees the external SOF directly.
        frame_input_ready <= cluster_ready;
    end generate;

    surface_build : if G_INCLUDE_SURFACE generate
        constant dimensions : std_logic_vector(31 downto 0) :=
            std_logic_vector(to_unsigned(FRAME_HEIGHT, 16)) &
            std_logic_vector(to_unsigned(FRAME_WIDTH, 16));
        signal filtered_data : std_logic_vector(31 downto 0);
        signal valid, sof, eol : std_logic;
        signal x : natural range 0 to FRAME_WIDTH-1 := 0;
        signal y : natural range 0 to FRAME_HEIGHT-1 := 0;
    begin
        assert FRAME_HEIGHT <= 65535 and FRAME_WIDTH <= 65535
            report "Surface filter frame dimensions must fit its 16-bit fields" severity failure;

        -- Snapshot host controls on the external SOF handshake. The surface core
        -- drains its last output before admitting the following frame.
        config_strobe <= rgb_streaming_pixels.valid and rgb_streaming_pixels.sof and frame_input_ready;

        surface_filter : entity work.surface_contour_select
            generic map (G_MAX_WIDTH => FRAME_WIDTH, G_MAX_HEIGHT => FRAME_HEIGHT,
                         G_PORTRAIT => G_SURFACE_PORTRAIT,
                         G_LEGACY_PORTRAIT => G_SURFACE_LEGACY_PORTRAIT)
            port map (
                aclk => clk, aresetn => rst_n, enable => use_surface,
                dimensions => dimensions,
                s_axis_tdata => "00" & rgb_streaming_pixels.red &
                                rgb_streaming_pixels.green & rgb_streaming_pixels.blue,
                s_axis_tvalid => rgb_streaming_pixels.valid,
                s_axis_tready => frame_input_ready,
                s_axis_tuser => rgb_streaming_pixels.sof, s_axis_tlast => rgb_streaming_pixels.eol,
                m_axis_tdata => filtered_data, m_axis_tvalid => valid, m_axis_tready => cluster_ready,
                m_axis_tuser => sof, m_axis_tlast => eol, filtered => open
            );

        -- Rebuild the fields missing from the AXI stream on its *output*
        -- handshake. Filter_Num_1 itself replicates and drains the image borders.
        cluster_in.valid <= valid;
        cluster_in.sof   <= sof;
        cluster_in.eol   <= eol;
        cluster_in.eof   <= '1' when eol = '1' and y = FRAME_HEIGHT-1 else '0';
        cluster_in.xcnt  <= x;
        cluster_in.ycnt  <= y;
        cluster_in.red   <= filtered_data(29 downto 20);
        cluster_in.green <= filtered_data(19 downto 10);
        cluster_in.blue  <= filtered_data(9 downto 0);

        raster : process(clk)
        begin
            if rising_edge(clk) then
                if rst_n = '0' then
                    x <= 0;
                    y <= 0;
                elsif valid = '1' and cluster_ready = '1' then
                    -- synthesis translate_off
                    assert (sof = '1') = (x = 0 and y = 0) report "Unexpected surface SOF" severity failure;
                    assert (eol = '1') = (x = FRAME_WIDTH-1) report "Unexpected surface EOL" severity failure;
                    -- synthesis translate_on
                    if eol = '1' then
                        x <= 0;
                        if y = FRAME_HEIGHT-1 then y <= 0; else y <= y + 1; end if;
                    else
                        x <= x + 1;
                    end if;
                end if;
            end if;
        end process;
    end generate;

    clustering : entity work.rgb_frame_kmeans
        generic map (
            W => FRAME_WIDTH, H => FRAME_HEIGHT, COLORS => COLORS,
            ITERATIONS => ITERATIONS, CARTOON => FILTER_ID = 1)
        port map (
            clk => clk, rst_n => rst_n, src => cluster_in,
            input_ready => cluster_ready, dst => pixel_out_rgb, output_ready => frame_output_ready,
            seed_select => centroid_lut_select, seed_data => centroid_lut_in,
            readback => centroid_lut_out, wr_index => k_ind_w, rd_index => k_ind_r,
            frame_config_strobe => config_strobe);
end architecture;
