library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;

-- Mixed-language hardware top. The centroid interface is the engine's native
-- interface. corrected_rgb is the image-balance diagnostic tap before styling.
entity rgb_stream is
    generic (
        G_WIDTH  : positive := 2048;
        G_HEIGHT : positive := 1152;
        -- File-based co-simulation feeds the output of the actual SV pipeline.
        G_PREPROCESSED_INPUT : boolean := false;
        G_PRESERVE_CAMERA_GAIN : integer range 0 to 1 := 0;
        G_MATTE_SIX : boolean := false;
        G_SURFACE_GRADE : integer range 0 to 3 := 0;
        G_LIVE_MATTE : boolean := false;
        G_FEEDBACK_MATTE : boolean := false
    );
    port (
        clk, rst_n           : in std_logic;
        rgb_streaming_pixels : in channel;
        centroid_lut_select  : in natural;
        centroid_lut_in      : in std_logic_vector(23 downto 0);
        centroid_lut_out     : out std_logic_vector(31 downto 0);
        k_ind_w, k_ind_r     : in natural;
        corrected_rgb        : out channel;
        pixel_out_rgb        : out channel;
        -- Sampled with corrected_rgb SOF. Box words contain four unsigned
        -- 16-bit fields: x_min, y_min, x_end (exclusive), y_end (exclusive).
        cfg_eye_enable : in std_logic := '0';
        cfg_eye0_box, cfg_eye1_box, cfg_eye2_box, cfg_eye3_box :
            in std_logic_vector(63 downto 0) := (others => '0');
        -- Optional four-row eyelid contours. Each record contains ten RGB-raster
        -- coordinates (inclusive): y0, y1, then four left/right pairs.
        cfg_eye_curve_mask, cfg_eye_curve_cap : in std_logic_vector(3 downto 0) := (others => '0');
        cfg_eye0_curve, cfg_eye1_curve, cfg_eye2_curve, cfg_eye3_curve :
            in std_logic_vector(159 downto 0) := (others => '0');
        cfg_eye_glint_enable : in std_logic := '0';
        cfg_eye_warm_mask : in std_logic_vector(3 downto 0) := (others => '0')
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
    component rgb_matte_preconditioner is
        generic (FRAME_WIDTH : integer := 2048; FRAME_HEIGHT : integer := 1152; SURFACE_GRADE : integer := 0);
        port (
            clk, rst_n, s_valid, s_sof, s_eol, s_eof : in std_logic;
            s_r, s_g, s_b : in std_logic_vector(7 downto 0);
            cfg_eye_enable : in std_logic;
            cfg_eye0_box, cfg_eye1_box, cfg_eye2_box, cfg_eye3_box : in std_logic_vector(63 downto 0);
            m_valid, m_sof, m_eol, m_eof : out std_logic;
            m_r, m_g, m_b : out std_logic_vector(7 downto 0);
            cfg_eye_curve_mask, cfg_eye_curve_cap : in std_logic_vector(3 downto 0);
            cfg_eye0_curve, cfg_eye1_curve, cfg_eye2_curve, cfg_eye3_curve : in std_logic_vector(159 downto 0);
            cfg_eye_glint_enable : in std_logic;
            cfg_eye_warm_mask : in std_logic_vector(3 downto 0)
        );
    end component;
    signal corrected, classifier_in, clustered : channel;
    signal palette_in : std_logic_vector(23 downto 0);
    constant LIVE_ENABLED : boolean := G_LIVE_MATTE or G_FEEDBACK_MATTE;
    signal read_address, write_address : natural;
    signal readback : std_logic_vector(31 downto 0);
    signal winner : natural range 1 to 30;
    signal color_family : natural range 0 to 7;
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

    -- A split-language replay already contains the final classifier input.
    matte_pixels : if not LIVE_ENABLED and G_MATTE_SIX and not G_PREPROCESSED_INPUT generate
        signal r, g, b : std_logic_vector(7 downto 0);
        signal x : raster_x;
        signal y : raster_y;
    begin
        matte : rgb_matte_preconditioner
            generic map (FRAME_WIDTH => G_WIDTH, FRAME_HEIGHT => G_HEIGHT, SURFACE_GRADE => G_SURFACE_GRADE)
            port map (
                clk => clk, rst_n => rst_n,
                cfg_eye_enable => cfg_eye_enable,
                cfg_eye0_box => cfg_eye0_box, cfg_eye1_box => cfg_eye1_box,
                cfg_eye2_box => cfg_eye2_box, cfg_eye3_box => cfg_eye3_box,
                cfg_eye_curve_mask => cfg_eye_curve_mask, cfg_eye_curve_cap => cfg_eye_curve_cap,
                cfg_eye_glint_enable => cfg_eye_glint_enable, cfg_eye_warm_mask => cfg_eye_warm_mask,
                cfg_eye0_curve => cfg_eye0_curve, cfg_eye1_curve => cfg_eye1_curve,
                cfg_eye2_curve => cfg_eye2_curve, cfg_eye3_curve => cfg_eye3_curve,
                s_valid => corrected.valid, s_sof => corrected.sof,
                s_eol => corrected.eol, s_eof => corrected.eof,
                s_r => corrected.red(9 downto 2), s_g => corrected.green(9 downto 2),
                s_b => corrected.blue(9 downto 2),
                m_valid => classifier_in.valid, m_sof => classifier_in.sof,
                m_eol => classifier_in.eol, m_eof => classifier_in.eof,
                m_r => r, m_g => g, m_b => b
            );
        classifier_in.red <= r & "00";
        classifier_in.green <= g & "00";
        classifier_in.blue <= b & "00";
        classifier_in.xcnt <= x;
        classifier_in.ycnt <= y;
        process (clk, rst_n)
        begin
            if rst_n = '0' then x <= 0; y <= 0;
            elsif rising_edge(clk) then advance(x, y, classifier_in);
            end if;
        end process;
    end generate;
    direct_pixels : if not LIVE_ENABLED and (not G_MATTE_SIX or G_PREPROCESSED_INPUT) generate
        classifier_in <= corrected;
    end generate;

    external_palette : if not LIVE_ENABLED generate
        palette_in <= centroid_lut_in; write_address <= k_ind_w; color_family <= 0;
    end generate;
    host_only : if not G_FEEDBACK_MATTE generate
        read_address <= k_ind_r; centroid_lut_out <= readback;
    end generate;
    live_palette : if LIVE_ENABLED generate
        signal styled : channel;
        signal styled_family : natural range 0 to 7;
        signal bin_address : natural;
        signal bin_color : std_logic_vector(23 downto 0);
    begin
        builder : entity work.rgb_live_palette
            generic map (WIDTH => G_WIDTH, HEIGHT => G_HEIGHT, TRAIN_FIXED_BINS => not G_FEEDBACK_MATTE)
            port map (clk, rst_n, corrected, styled, styled_family, bin_address, bin_color);
        fixed_bins : if not G_FEEDBACK_MATTE generate
            classifier_in <= styled; color_family <= styled_family;
            write_address <= bin_address; palette_in <= bin_color;
        end generate;
        feedback : if G_FEEDBACK_MATTE generate
            signal probe_address : natural;
            signal host_read, host_response : boolean;
        begin
            surface : entity work.rgb_feedback_surface
                port map (clk, rst_n, styled, styled_family, classifier_in, color_family);
            trainer : entity work.rgb_feedback_palette
                generic map (WIDTH => G_WIDTH, HEIGHT => G_HEIGHT)
                port map (clk, rst_n, classifier_in, clustered, winner, not host_read,
                          readback, probe_address, write_address, palette_in);
            host_read <= k_ind_r>=31 and k_ind_r<=60;
            read_address <= k_ind_r when host_read else probe_address;
            process(clk)
            begin
                if rising_edge(clk) then host_response <= rst_n='1' and host_read; end if;
            end process;
            centroid_lut_out <= readback when host_response else (others => '0');
        end generate;
    end generate;
    cluster : entity work.rgb_kmeans_cluster_engine
        generic map (G_LIVE_MATTE => LIVE_ENABLED)
        port map (
            clk => clk, rst_n => rst_n, rgb_streaming_pixels => classifier_in,
            centroid_lut_select => centroid_lut_select, centroid_lut_in => palette_in,
            centroid_lut_out => readback, live_color_family => color_family, live_winner => winner,
            k_ind_w => write_address, k_ind_r => read_address,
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
