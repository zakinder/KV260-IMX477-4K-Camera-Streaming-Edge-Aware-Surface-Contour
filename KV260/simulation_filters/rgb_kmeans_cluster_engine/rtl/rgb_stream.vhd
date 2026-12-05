library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;

-- Mixed-language hardware top. The centroid interface is the engine's native
-- interface. corrected_rgb exposes the exact pixel presented for comparison.
entity rgb_stream is
    generic (
        G_WIDTH  : positive := 2048;
        G_HEIGHT : positive := 1152;
        -- File-based co-simulation feeds the output of the actual SV pipeline.
        G_PREPROCESSED_INPUT : boolean := false;
        G_PRESERVE_CAMERA_GAIN : integer range 0 to 1 := 0
    );
    port (
        clk, rst_n           : in std_logic;
        rgb_streaming_pixels : in channel;
        centroid_lut_select  : in natural;
        centroid_lut_in      : in std_logic_vector(23 downto 0);
        centroid_lut_out     : out std_logic_vector(31 downto 0);
        k_ind_w, k_ind_r     : in natural;
        corrected_rgb        : out channel;
        pixel_out_rgb        : out channel
    );
end entity;

architecture rtl of rgb_stream is
    component rgb_image_balance is
        generic (
            FRAME_WIDTH : integer := 2048;
            FRAME_HEIGHT : integer := 1152;
            GREEN_SURFACES : bit := '1';
            REFERENCE_BALANCE : bit := '1';
            PRESERVE_CAMERA_GAIN : integer := 0
        );
        port (
            clk, rst_n, s_valid, s_sof, s_eol : in std_logic;
            s_r, s_g, s_b : in std_logic_vector(7 downto 0);
            m_valid, m_sof, m_eol, m_eof : out std_logic;
            m_r, m_g, m_b : out std_logic_vector(7 downto 0)
        );
    end component;
    signal corrected, clustered : channel;
    subtype raster_x is natural range 0 to G_WIDTH-1;
    subtype raster_y is natural range 0 to G_HEIGHT-1;
    signal out_x : raster_x;
    signal out_y : raster_y;

    -- Advance on emitted pixels so bubbles and the window drain do not shift
    -- coordinates. Keep the counters at the next valid raster position.
    procedure advance(signal x : inout raster_x; signal y : inout raster_y; signal pixel : in channel) is
    begin
        if pixel.valid = '1' then
            if pixel.eol = '1' then
                x <= 0;
                if pixel.eof = '1' then y <= 0; else y <= y + 1; end if;
            else
                x <= x + 1;
            end if;
        end if;
    end procedure;
begin
    condition_pixels : if not G_PREPROCESSED_INPUT generate
        signal r, g, b : std_logic_vector(7 downto 0);
        signal x : raster_x;
        signal y : raster_y;
    begin
        isp : rgb_image_balance
            generic map (FRAME_WIDTH => G_WIDTH, FRAME_HEIGHT => G_HEIGHT,
                         PRESERVE_CAMERA_GAIN => G_PRESERVE_CAMERA_GAIN)
            port map (
                clk => clk, rst_n => rst_n,
                s_valid => rgb_streaming_pixels.valid, s_sof => rgb_streaming_pixels.sof,
                s_eol => rgb_streaming_pixels.eol,
                s_r => rgb_streaming_pixels.red(9 downto 2),
                s_g => rgb_streaming_pixels.green(9 downto 2),
                s_b => rgb_streaming_pixels.blue(9 downto 2),
                m_valid => corrected.valid, m_sof => corrected.sof,
                m_eol => corrected.eol, m_eof => corrected.eof,
                m_r => r, m_g => g, m_b => b
            );
        corrected.red <= r & "00";
        corrected.green <= g & "00";
        corrected.blue <= b & "00";
        corrected.xcnt <= x;
        corrected.ycnt <= y;
        process (clk, rst_n)
        begin
            if rst_n = '0' then x <= 0; y <= 0;
            elsif rising_edge(clk) then advance(x, y, corrected);
            end if;
        end process;
    end generate;
    replay_pixels : if G_PREPROCESSED_INPUT generate
        corrected <= rgb_streaming_pixels;
    end generate;
    corrected_rgb <= corrected;

    cluster : entity work.rgb_kmeans_cluster_engine
        port map (
            clk => clk, rst_n => rst_n, rgb_streaming_pixels => corrected,
            centroid_lut_select => centroid_lut_select, centroid_lut_in => centroid_lut_in,
            centroid_lut_out => centroid_lut_out, k_ind_w => k_ind_w, k_ind_r => k_ind_r,
            pixel_out_rgb => clustered
        );
    process (clk, rst_n)
    begin
        if rst_n = '0' then out_x <= 0; out_y <= 0;
        elsif rising_edge(clk) then advance(out_x, out_y, clustered);
        end if;
    end process;
    pixel_out_rgb <= (valid => clustered.valid, sof => clustered.sof,
                      eol => clustered.eol, eof => clustered.eof,
                      red => clustered.red, green => clustered.green, blue => clustered.blue,
                      xcnt => out_x, ycnt => out_y);
end architecture;
