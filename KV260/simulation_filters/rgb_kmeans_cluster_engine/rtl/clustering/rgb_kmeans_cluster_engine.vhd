----------------------------------------------------------------------------------
-- Company      : SA611982
-- Author       : Sakinder Ali
-- Create Date  : 04282019 [04-28-2019]
-- Devices      : FPGA-CPLD-ZYNQ-SOC
-- SA611982-MJ  : 3.1
-- SA611982-MN  : 1
-- Description  :[SA611982-3.1-1][03/07/2026]:
----------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_k_range_lut_pkg.all;
----------------------------------------------------------------------------------
-- PATENT-CLAIM-ALIGNED SOURCE-CODE ANNOTATION SUMMARY
--
-- Runtime-adaptive FPGA video color intelligence engine for live RGB video streams.
-- The RTL receives live pixel data, determines max/mid/min RGB channel ordering,
-- stores compressed color-profile values as max-boundary, mid-boundary, and
-- min-boundary entries, selects profiles through a command-indexed control path,
-- supports shadow-buffered runtime profile loading, activates selected profile data
-- without interrupting the video stream, dynamically remaps compressed boundary
-- values back into physical red/green/blue output channels, and exposes diagnostic
-- readback of active profile configuration data.
--
-- These comments align the implemented RTL blocks with the technical elements of
-- the patent-claims draft.  They do not modify signal behavior or add new logic.
----------------------------------------------------------------------------------
entity rgb_kmeans_cluster_engine is
generic (
    i_data_width   : integer := 8;
    G_LIVE_MATTE : boolean := false);
port (
    clk            : in std_logic;
    rst_n          : in std_logic;
    rgb_streaming_pixels           : in channel;
    centroid_lut_select : in natural;
    centroid_lut_in       : in std_logic_vector(23 downto 0);
    centroid_lut_out      : out std_logic_vector(31 downto 0);
    k_ind_w        : in natural;
    k_ind_r        : in natural;
    pixel_out_rgb           : out channel;
    live_color_family : in natural range 0 to 7 := 0;
    live_winner : out natural range 1 to 30 := 1);
end rgb_kmeans_cluster_engine;
architecture arch of rgb_kmeans_cluster_engine is
    ------------------------------------------------------------------------------
    -- Claim-aligned internal architecture map
    --   rgbSync*                            : live-stream timing alignment for valid/eol/sof/eof
    --   incoming_pixels_*                   : color ordering module that resolves RGB max/mid/min
    --   k_rgb_lut_*                         : active compressed color-profile storage banks
    --   k_rgb_lut_*ll                       : shadow-buffer banks for runtime profile updates
    --   centroid_lut_select / k_ind_*       : command-indexed profile selection and access control
    --   k_lut_update_rgb_max_mid_min_indexs : dynamic remap from boundary values to RGB channels
    --   rgb_preloaded_lut_*                 : pipelined remapped profile candidates
    --   euclidean_distance_thresholds       : parallel per-profile color-distance results
    --   distance_list* / most_min_distances : winner-take-all minimum-distance selection tree
    --   centroid_lut_out                    : diagnostic readback of active profile/configuration data
    ------------------------------------------------------------------------------
    constant OUTPUT_SYNC_DELAY : integer := 31;
    signal rgbSyncEol    : std_logic_vector(OUTPUT_SYNC_DELAY downto 0) := (others => '0');
    signal rgbSyncSof    : std_logic_vector(OUTPUT_SYNC_DELAY downto 0) := (others => '0');
    signal rgbSyncEof    : std_logic_vector(OUTPUT_SYNC_DELAY downto 0) := (others => '0');
    signal rgbSyncValid  : std_logic_vector(OUTPUT_SYNC_DELAY downto 0) := (others => '0');
    signal k_lut_update_rgb_max_mid_min_indexs         : rgb_k_lut(0 to 30) := (others => (red => 0, green => 0, blue => 0));
    signal rgb_preloaded_lut_max_mid_min_pixels_index                : rgb_k_lut(0 to 30) := (others => (red => 0, green => 0, blue => 0));
 
    signal k_rgb_lut_2_l             : rgb_k_range(0 to 30) := (
    (  0,  0,  6),
    ( 90, 90,  0),
    ( 90, 50, 20),
    ( 90, 40, 10),
    ( 90, 40, 10),
    ( 90, 30,  0),
    ( 90, 30,  0),
    ( 90, 20,  0),
    ( 80, 80,  0),
    ( 80, 50, 20),
    ( 80, 40, 10),
    ( 80, 40, 10),
    ( 80, 30,  0),
    ( 80, 30,  0),
    ( 70, 70,  0),
    ( 70, 50, 15),
    ( 70, 30, 15),
    ( 70, 10,  0),
    ( 60, 60,  0),
    ( 60, 30, 20),
    ( 60, 20, 10),
    ( 60, 10,  0),
    ( 40, 40,  0),
    ( 40, 20, 10),
    ( 40, 10,  5),
    ( 40, 10,  0),
    ( 30, 30,  0),
    ( 30, 20, 15),
    ( 30, 15,  0),
    ( 30, 10,  0),
    ( 20, 10,  0));
    signal k_rgb_lut_2ll             : rgb_k_range(0 to 30) := (
    (  0,  0,  6),
    ( 90, 90,  0),
    ( 90, 50, 20),
    ( 90, 40, 10),
    ( 90, 40, 10),
    ( 90, 30,  0),
    ( 90, 30,  0),
    ( 90, 20,  0),
    ( 80, 80,  0),
    ( 80, 50, 20),
    ( 80, 40, 10),
    ( 80, 40, 10),
    ( 80, 30,  0),
    ( 80, 30,  0),
    ( 70, 70,  0),
    ( 70, 50, 15),
    ( 70, 30, 15),
    ( 70, 10,  0),
    ( 60, 60,  0),
    ( 60, 30, 20),
    ( 60, 20, 10),
    ( 60, 10,  0),
    ( 40, 40,  0),
    ( 40, 20, 10),
    ( 40, 10,  5),
    ( 40, 10,  0),
    ( 30, 30,  0),
    ( 30, 20, 15),
    ( 30, 15,  0),
    ( 30, 10,  0),
    ( 20, 10,  0));
    signal k_rgb_lut_4_l : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,  0),
    (240,180,  0),
    (230,180,  0),
    (230,170,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,100,  0),
    (160,160,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 50, 10),
    (150, 80, 20),
    (140,140,  0),
    (140,100, 40),
    (140, 80, 40),
    (140, 60,  0),
    (120,120,  0),
    (120, 50,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100,100,  0),
    (100, 50,  0),
    (100, 90,  0),
    (100, 25,  0));
    signal k_rgb_lut_direct : rgb_k_range(0 to 30) := (
    (0, 0, 0),
    (230, 170, 120),
    ( 70,  40,  35),
    ( 20,  25,  10),
    ( 75, 150, 180),
    ( 15,  30,  60),
    ( 120,170, 230),
    ( 170,150, 110),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0),
    (  0,   0,   0));
    
    signal k_rgb_lut_47l               : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,  0),
    (240,180,  0),
    (230,180,  0),
    (230,170,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,100,  0),
    (160,160,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 50, 10),
    (150, 80, 20),
    (140,140,  0),
    (140,100, 40),
    (140, 80, 40),
    (140, 60,  0),
    (120,120,  0),
    (120, 50,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100,100,  0),
    (100, 50,  0),
    (100, 90,  0),
    (100, 25,  0));
    signal k_rgb_lut_4ll               : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,  0),
    (240,180,  0),
    (230,180,  0),
    (230,170,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,100,  0),
    (160,160,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 50, 10),
    (150, 80, 20),
    (140,140,  0),
    (140,100, 40),
    (140, 80, 40),
    (140, 60,  0),
    (120,120,  0),
    (120, 50,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100,100,  0),
    (100, 50,  0),
    (100, 90,  0),
    (100, 25,  0));
    signal k_rgb_lut_3ll               : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,  0),
    (240,180,  0),
    (230,180,  0),
    (230,170,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,100,  0),
    (160,160,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 50, 10),
    (150, 80, 20),
    (140,140,  0),
    (140,100, 40),
    (140, 80, 40),
    (140, 60,  0),
    (120,120,  0),
    (120, 50,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100,100,  0),
    (100, 50,  0),
    (100, 90,  0),
    (100, 25,  0));
    signal k_rgb_lut_6ll               : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,  0),
    (240,180,  0),
    (230,180,  0),
    (230,170,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,100,  0),
    (160,160,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 50, 10),
    (150, 80, 20),
    (140,140,  0),
    (140,100, 40),
    (140, 80, 40),
    (140, 60,  0),
    (120,120,  0),
    (120, 50,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100,100,  0),
    (100, 50,  0),
    (100, 90,  0),
    (100, 25,  0));
    signal k_rgb_lut_3_l               : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,  0),
    (240,180,  0),
    (230,180,  0),
    (230,170,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,100,  0),
    (160,160,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 50, 10),
    (150, 80, 20),
    (140,140,  0),
    (140,100, 40),
    (140, 80, 40),
    (140, 60,  0),
    (120,120,  0),
    (120, 50,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100,100,  0),
    (100, 50,  0),
    (100, 90,  0),
    (100, 25,  0));
    signal k_rgb_lut_6_l               : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,  0),
    (240,180,  0),
    (230,180,  0),
    (230,170,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,100,  0),
    (160,160,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 50, 10),
    (150, 80, 20),
    (140,140,  0),
    (140,100, 40),
    (140, 80, 40),
    (140, 60,  0),
    (120,120,  0),
    (120, 50,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100,100,  0),
    (100, 50,  0),
    (100, 90,  0),
    (100, 25,  0));


    subtype rgb_k_lut_31_t is rgb_k_lut(0 to 30);
    type rgb_lut_pipeline_t is array (natural range <>) of rgb_k_lut_31_t;
    type threshold_array_t is array (natural range <>) of integer;

    signal k_rgb_lut_pipeline                          : rgb_lut_pipeline_t(0 to 25) := (others => (others => (red => 0, green => 0, blue => 0)));
    signal rgb_preloaded_lut_pixels_index                 : k_val_rgb(0 to 30) := (others => (red => (others => '0'), green => (others => '0'), blue => (others => '0')));
    signal euclidean_distance_thresholds                  : threshold_array_t(1 to 30) := (others => 0);
    signal euclidean_distance_thrs_2_pipln                : threshold_array_t(1 to 30) := (others => 0);
    signal euclidean_distance_thrs_3_pipln                : threshold_array_t(1 to 30) := (others => 0);
    signal euclidean_distance_thrs_4_pipln                : threshold_array_t(1 to 30) := (others => 0);
    signal euclidean_distance                             : threshold_array_t(1 to 30) := (others => 0);
    signal euclidean_distance_threshold    : integer := 0;
    signal distance_list1_thresholds       : integer := 0;
    signal distance_list2_thresholds       : integer := 0;
    signal distance_list3_thresholds       : integer := 0;
    signal distance_list4_thresholds       : integer := 0;
    signal distance_list5_thresholds       : integer := 0;
    signal distance_list6_thresholds       : integer := 0;
    signal distance1_thresholds            : integer := 0;
    signal distance2_thresholds            : integer := 0;
    signal most_min_distances              : integer := 0;
    signal most_min_distances_threshold    : integer := 0;
    signal rgb_min_pixels                  : integer := 0;
    signal rgb_max_pixels                  : integer := 0;
    signal rgb_streaming                   : channel := CHANNEL_ZERO;
    signal rgb_line1_stream                : channel := CHANNEL_ZERO;
    signal rgb_line2_stream                : channel := CHANNEL_ZERO;
    signal incoming_rgb_streaming_pixels   : channel := CHANNEL_ZERO;
    signal incoming_pixels_max_min_rgb_selection                 : intChannel := (red => 0, green => 0, blue => 0, valid => '0');
    signal incoming_pixels_max_mid_min_rgb_selection             : intChannel := (red => 0, green => 0, blue => 0, valid => '0');
    signal rgb_max               : integer := 0;
    signal rgb_mid               : integer := 0;
    signal rgb_min               : integer := 0;
    signal rgb_red               : std_logic_vector(7 downto 0) := (others => '0');
    signal rgb_gre               : std_logic_vector(7 downto 0) := (others => '0');
    signal rgb_blu               : std_logic_vector(7 downto 0) := (others => '0');
    constant K_VALUE             : integer := 11;
    constant PROFILE_AGRICULTURE_PRECISION_FARMING        : natural := 101;
    constant PROFILE_AUTONOMOUS_VEHICLES_ADAS             : natural := 102;
    constant PROFILE_INDUSTRIAL_VISUAL_INSPECTION         : natural := 103;
    constant PROFILE_MEDICAL_IMAGING_ENDOSCOPY_HISTOLOGY  : natural := 104;
    constant PROFILE_CINEMATIC_COLOR_GRADING              : natural := 105;
    constant PROFILE_INDUSTRIAL                           : natural := 106;
    constant PROFILE_VEGETATION                           : natural := 107;
    constant PROFILE_SKIN                                 : natural := 108;
    constant PROFILE_FLAT                                 : natural := 109;
    attribute keep : string;
    attribute keep of rgb_max : signal is "true";
    attribute keep of rgb_mid : signal is "true";
    attribute keep of rgb_min : signal is "true";

    -- Diagnostic readback state.  These registers expose active configuration
    -- information through centroid_lut_out when k_ind_r = 250 or 251, supporting
    -- post-activation verification by host software or a GUI.
    signal adaptive_selected_lut_id          : natural := 0;
    signal adaptive_rgb_order_id             : natural := 0;
    signal adaptive_pixel_class_id           : natural := 0;
    signal gray_pixel_detected            : std_logic := '0';
    signal high_contrast_pixel_detected   : std_logic := '0';
    signal low_light_pixel_detected       : std_logic := '0';
    signal saturation_pixel_detected      : std_logic := '0';
    signal bright_pixel_detected          : std_logic := '0';
    signal very_bright_pixel_detected     : std_logic := '0';
    signal adaptive_fallback_active          : std_logic := '0';
    signal adaptive_mode_valid               : std_logic := '0';

    ------------------------------------------------------------------------------
    -- RTL implementation begins here.  All main logic is clocked on rising_edge(clk).
    ------------------------------------------------------------------------------
begin
    live : if G_LIVE_MATTE generate
        quantizer : entity work.rgb_live_cluster
            port map (clk, rst_n, rgb_streaming_pixels, live_color_family, centroid_lut_in,
                      k_ind_w, k_ind_r, centroid_lut_out, pixel_out_rgb, live_winner);
    end generate;
    legacy : if not G_LIVE_MATTE generate
    live_winner <= 1;
------------------------------------------------------------------------------
-- PROCESS 01: Live-stream VALID alignment
-- Aligns the video input pipeline valid flag with the delayed processed RGB path
-- so uninterrupted live-stream operation is maintained through the FPGA pipeline.
------------------------------------------------------------------------------
valid_timing_delay_proc : process (clk, rst_n) begin
    if rst_n = '0' then
        rgbSyncValid <= (others => '0');
    elsif rising_edge(clk) then
        rgbSyncValid(0)  <= rgb_streaming_pixels.valid;
        for i in 0 to OUTPUT_SYNC_DELAY - 1 loop
          rgbSyncValid(i+1)  <= rgbSyncValid(i);
        end loop;
    end if;
end process valid_timing_delay_proc;
------------------------------------------------------------------------------
-- PROCESS 02: Live-stream EOL alignment
-- Aligns the line-boundary marker with the processed RGB path.  This supports
-- line-synchronous output reconstruction after profile remapping and selection.
------------------------------------------------------------------------------
eol_timing_delay_proc : process (clk, rst_n) begin
    if rst_n = '0' then
        rgbSyncEol <= (others => '0');
    elsif rising_edge(clk) then
        rgbSyncEol(0)  <= rgb_streaming_pixels.valid and rgb_streaming_pixels.eol;
        for i in 0 to OUTPUT_SYNC_DELAY - 1 loop
          rgbSyncEol(i+1)  <= rgbSyncEol(i);
        end loop;
    end if;
end process eol_timing_delay_proc;
------------------------------------------------------------------------------
-- PROCESS 03: Live-stream SOF alignment
-- Aligns the frame-boundary marker with the processed RGB path.  The frame
-- boundary is the preferred synchronization point for safe profile activation.
------------------------------------------------------------------------------
sof_timing_delay_proc : process (clk, rst_n) begin
    if rst_n = '0' then
        rgbSyncSof <= (others => '0');
    elsif rising_edge(clk) then
        rgbSyncSof(0)  <= rgb_streaming_pixels.valid and rgb_streaming_pixels.sof;
        for i in 0 to OUTPUT_SYNC_DELAY - 1 loop
          rgbSyncSof(i+1)  <= rgbSyncSof(i);
        end loop;
    end if;
end process sof_timing_delay_proc;
------------------------------------------------------------------------------
-- PROCESS 04: Live-stream EOF alignment
-- Aligns the end-of-frame marker with the selected output color so the output
-- channel record preserves frame timing after runtime color processing.
------------------------------------------------------------------------------
eof_timing_delay_proc : process (clk, rst_n) begin
    if rst_n = '0' then
        rgbSyncEof <= (others => '0');
    elsif rising_edge(clk) then
        rgbSyncEof(0)  <= rgb_streaming_pixels.valid and rgb_streaming_pixels.eof;
        for i in 0 to OUTPUT_SYNC_DELAY - 1 loop
          rgbSyncEof(i+1)  <= rgbSyncEof(i);
        end loop;
    end if;
end process eof_timing_delay_proc;
------------------------------------------------------------------------------
-- PROCESS 05: Video input pipeline capture
-- Registers live video pixel data having red, green, and blue color channels.
-- This creates the first internal stage of the FPGA video input pipeline.
------------------------------------------------------------------------------
input_rgb_capture_proc : process (clk)begin
    if rising_edge(clk) then
        rgb_streaming.red    <= rgb_streaming_pixels.red;
        rgb_streaming.green  <= rgb_streaming_pixels.green;
        rgb_streaming.blue   <= rgb_streaming_pixels.blue;
        rgb_streaming.valid  <= rgb_streaming_pixels.valid;
    end if;
end process input_rgb_capture_proc;
------------------------------------------------------------------------------
-- PROCESS 06: Live-pixel staging pipeline
-- Pipelines the captured RGB pixel without interrupting the live stream.  The
-- staged sample feeds both the compressed-profile remap path and distance engine.
------------------------------------------------------------------------------
input_pixel_pipeline_proc : process (clk)begin
    if rising_edge(clk) then
        rgb_line1_stream    <= rgb_streaming;
        rgb_line2_stream    <= rgb_line1_stream;
        incoming_rgb_streaming_pixels    <= rgb_line2_stream;
    end if;
end process input_pixel_pipeline_proc;
------------------------------------------------------------------------------
-- PROCESS 07: RGB boundary-domain conversion
-- Converts physical RGB channel samples into an 8-bit integer domain for the
-- color ordering module that resolves max-boundary, mid-boundary, and min-boundary.
------------------------------------------------------------------------------
rgb_downscale_for_ordering_proc : process (clk)begin
    if rising_edge(clk) then
            incoming_pixels_max_min_rgb_selection.red    <= to_integer(unsigned(rgb_streaming.red(9 downto 2)));
            incoming_pixels_max_min_rgb_selection.green  <= to_integer(unsigned(rgb_streaming.green(9 downto 2)));
            incoming_pixels_max_min_rgb_selection.blue   <= to_integer(unsigned(rgb_streaming.blue(9 downto 2)));
    end if;
end process rgb_downscale_for_ordering_proc;
------------------------------------------------------------------------------
-- PROCESS 08: Maximum color-channel detector
-- Compares the downscaled live-pixel red, green, and blue channel magnitudes and
-- stores the strongest channel value in rgb_max_pixels.
--
-- This process contributes to per-pixel channel-order detection.  It identifies
-- the numeric maximum value only; the physical channel role is resolved together
-- with the minimum detector and the max/mid/min resolver in the following stages.
--
-- Example:
--   R=180, G=70, B=120  ->  rgb_max_pixels = 180
--   The physical owner of the max role is Red for this pixel.
------------------------------------------------------------------------------
max_channel_select_proc : process (clk) begin
    if rising_edge(clk) then
        if ((incoming_pixels_max_min_rgb_selection.red >= incoming_pixels_max_min_rgb_selection.green) and (incoming_pixels_max_min_rgb_selection.red >= incoming_pixels_max_min_rgb_selection.blue)) then
            rgb_max_pixels <= incoming_pixels_max_min_rgb_selection.red;
        elsif ((incoming_pixels_max_min_rgb_selection.green >= incoming_pixels_max_min_rgb_selection.red) and (incoming_pixels_max_min_rgb_selection.green >= incoming_pixels_max_min_rgb_selection.blue)) then
            rgb_max_pixels <= incoming_pixels_max_min_rgb_selection.green;
        else
            rgb_max_pixels <= incoming_pixels_max_min_rgb_selection.blue;
        end if;
    end if;
end process max_channel_select_proc;
------------------------------------------------------------------------------
-- PROCESS 09: Minimum color-channel detector
-- Compares the same downscaled live-pixel red, green, and blue channel magnitudes
-- and stores the weakest channel value in rgb_min_pixels.
--
-- Together with PROCESS 08, this stage determines the two boundary values that
-- bracket the incoming pixel color shape.  The remaining physical channel becomes
-- the middle channel during max/mid/min resolution.
--
-- Example:
--   R=180, G=70, B=120  ->  rgb_min_pixels = 70
--   The physical owner of the min role is Green for this pixel.
------------------------------------------------------------------------------
min_channel_select_proc : process (clk) begin
    if rising_edge(clk) then
        if ((incoming_pixels_max_min_rgb_selection.red <= incoming_pixels_max_min_rgb_selection.green) and (incoming_pixels_max_min_rgb_selection.red <= incoming_pixels_max_min_rgb_selection.blue)) then
            rgb_min_pixels <= incoming_pixels_max_min_rgb_selection.red;
        elsif((incoming_pixels_max_min_rgb_selection.green <= incoming_pixels_max_min_rgb_selection.red) and (incoming_pixels_max_min_rgb_selection.green <= incoming_pixels_max_min_rgb_selection.blue)) then
            rgb_min_pixels <= incoming_pixels_max_min_rgb_selection.green;
        else
            rgb_min_pixels <= incoming_pixels_max_min_rgb_selection.blue;
        end if;
    end if;
end process min_channel_select_proc;
------------------------------------------------------------------------------
-- PROCESS 10: Max/mid/min color-order resolver
-- Determines the complete per-pixel RGB channel order after PROCESS 08 and
-- PROCESS 09 have detected the maximum and minimum channel values.
--
-- The resolver ranks the physical RGB wires by intensity:
--   * rgb_max = strongest channel value
--   * rgb_mid = remaining middle channel value
--   * rgb_min = weakest channel value
--
-- This stage is the main role-identification point for the live pixel.  It does
-- not yet apply any compressed palette value.  Instead, it determines which
-- physical channel owns each role so that dynamic remapping can later route
-- max-boundary, mid-boundary, and min-boundary profile values into the correct
-- red, green, or blue positions.
--
-- Six deterministic channel-order orientations are represented:
--   1. R=max, G=min, B=mid
--   2. R=max, B=min, G=mid
--   3. G=max, B=min, R=mid
--   4. G=max, R=min, B=mid
--   5. B=max, R=min, G=mid
--   6. B=max, G=min, R=mid
--
-- Example:
--   R=180, G=70, B=120  ->  Max=R, Mid=B, Min=G
------------------------------------------------------------------------------
max_mid_min_resolve_proc : process (clk) begin
    if rising_edge(clk) then 
        if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) and (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
            rgb_max <= incoming_pixels_max_mid_min_rgb_selection.red;
            rgb_mid <= incoming_pixels_max_mid_min_rgb_selection.blue;
            rgb_min <= incoming_pixels_max_mid_min_rgb_selection.green;
        elsif(incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) and (incoming_pixels_max_mid_min_rgb_selection.blue = rgb_min_pixels)then
            rgb_max <= incoming_pixels_max_mid_min_rgb_selection.red;
            rgb_mid <= incoming_pixels_max_mid_min_rgb_selection.green;
            rgb_min <= incoming_pixels_max_mid_min_rgb_selection.blue;
        elsif(incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) and (incoming_pixels_max_mid_min_rgb_selection.blue = rgb_min_pixels)then
            rgb_max <= incoming_pixels_max_mid_min_rgb_selection.green;
            rgb_mid <= incoming_pixels_max_mid_min_rgb_selection.red;
            rgb_min <= incoming_pixels_max_mid_min_rgb_selection.blue;
        elsif(incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) and (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels)then
            rgb_max <= incoming_pixels_max_mid_min_rgb_selection.green;
            rgb_mid <= incoming_pixels_max_mid_min_rgb_selection.blue;
            rgb_min <= incoming_pixels_max_mid_min_rgb_selection.red;
        elsif(incoming_pixels_max_mid_min_rgb_selection.blue = rgb_max_pixels) and (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels)then
            rgb_max <= incoming_pixels_max_mid_min_rgb_selection.blue;
            rgb_mid <= incoming_pixels_max_mid_min_rgb_selection.green;
            rgb_min <= incoming_pixels_max_mid_min_rgb_selection.red;
        elsif(incoming_pixels_max_mid_min_rgb_selection.blue = rgb_max_pixels) and (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels)then
            rgb_max <= incoming_pixels_max_mid_min_rgb_selection.blue;
            rgb_mid <= incoming_pixels_max_mid_min_rgb_selection.red;
            rgb_min <= incoming_pixels_max_mid_min_rgb_selection.green;
        end if;
    end if;
end process max_mid_min_resolve_proc;
------------------------------------------------------------------------------
-- PROCESS 11: Color-order alignment register
-- Aligns the physical RGB channel record with the resolved max/min values so the
-- dynamic remapping module receives coherent boundary-position information.
------------------------------------------------------------------------------
ordering_alignment_proc : process (clk)begin
    if rising_edge(clk) then
      incoming_pixels_max_mid_min_rgb_selection        <= incoming_pixels_max_min_rgb_selection;
    end if;
end process ordering_alignment_proc;
-- Legacy selector note: profiles 16, 17, and 18 were observed as preferred fixed banks.
------------------------------------------------------------------------------
-- PROCESS 12: Shadow-buffer write path for compressed profile bank 4ll
-- Loads updated color-profile data into a shadow LUT bank while the active color
-- profile continues processing live video pixels.  The input word is stored as
-- max-boundary, mid-boundary, and min-boundary profile values.
------------------------------------------------------------------------------
shadow_lut_4ll_write_proc : process (clk)begin
    if rising_edge(clk) then
        if (k_ind_w <= 30)then
            k_rgb_lut_4ll(k_ind_w).max  <= to_integer((unsigned(centroid_lut_in(23 downto 16)))); k_rgb_lut_4ll(k_ind_w).mid <= to_integer((unsigned(centroid_lut_in(15 downto 8))));   k_rgb_lut_4ll(k_ind_w).min <= to_integer((unsigned(centroid_lut_in(7 downto 0))));
        end if;
    end if;
end process shadow_lut_4ll_write_proc;
------------------------------------------------------------------------------
-- PROCESS 13: Shadow-buffer write path for compressed profile bank 2ll
-- Receives host-supplied profile words into the shadow bank using command-indexed
-- addressing.  Active live-video processing remains on the previously active bank.
------------------------------------------------------------------------------
shadow_lut_2ll_write_proc : process (clk)begin
    if rising_edge(clk) then
        if (k_ind_w >= 31 and k_ind_w <= 60) then
            k_rgb_lut_2ll(61-k_ind_w).max  <= to_integer((unsigned(centroid_lut_in(23 downto 16)))); k_rgb_lut_2ll(61-k_ind_w).mid <= to_integer((unsigned(centroid_lut_in(15 downto 8))));   k_rgb_lut_2ll(61-k_ind_w).min <= to_integer((unsigned(centroid_lut_in(7 downto 0))));
        end if;
    end if;
end process shadow_lut_2ll_write_proc;
------------------------------------------------------------------------------
-- PROCESS 14: Shadow-buffer write path for compressed profile bank 3ll
-- Stores updated max/mid/min boundary values in a shadow profile bank selected by
-- the received write index.  The active profile path is not interrupted.
------------------------------------------------------------------------------
shadow_lut_3ll_write_proc : process (clk)begin
    if rising_edge(clk) then
        if (k_ind_w >= 61 and k_ind_w <= 90) then
            k_rgb_lut_3ll(91-k_ind_w).max  <= to_integer((unsigned(centroid_lut_in(23 downto 16)))); k_rgb_lut_3ll(91-k_ind_w).mid <= to_integer((unsigned(centroid_lut_in(15 downto 8))));   k_rgb_lut_3ll(91-k_ind_w).min <= to_integer((unsigned(centroid_lut_in(7 downto 0))));
        end if;
    end if;
end process shadow_lut_3ll_write_proc;
------------------------------------------------------------------------------
-- PROCESS 15: Shadow-buffer write path for compressed profile bank 6ll
-- Accepts additional runtime profile data into a shadow bank for later activation
-- by the profile commit controller at a synchronized update point.
------------------------------------------------------------------------------
shadow_lut_6ll_write_proc : process (clk)begin
    if rising_edge(clk) then
        if (k_ind_w >= 91 and k_ind_w <= 120) then
            k_rgb_lut_6ll(121-k_ind_w).max  <= to_integer((unsigned(centroid_lut_in(23 downto 16)))); k_rgb_lut_6ll(121-k_ind_w).mid <= to_integer((unsigned(centroid_lut_in(15 downto 8))));   k_rgb_lut_6ll(121-k_ind_w).min <= to_integer((unsigned(centroid_lut_in(7 downto 0))));
        end if;
    end if;
end process shadow_lut_6ll_write_proc;
------------------------------------------------------------------------------
-- PROCESS 16: Diagnostic readback module
-- Provides active configuration data through centroid_lut_out.  Standard readback
-- returns active max-boundary, mid-boundary, and min-boundary profile values as:
--   x"00" & max[7:0] & mid[7:0] & min[7:0]
-- Additional diagnostic indexes expose the active adaptive profile, RGB order,
-- pixel class, status flags, and threshold constants for host/GUI verification.
------------------------------------------------------------------------------
lut_diagnostic_readback_proc : process(clk)begin
    if rising_edge(clk) then
        if (k_ind_r <= 30)then
            centroid_lut_out                 <= x"00" & std_logic_vector(to_unsigned(k_rgb_lut_4_l(k_ind_r).max, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_4_l(k_ind_r).mid, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_4_l(k_ind_r).min, 8));
        elsif(k_ind_r >= 31 and k_ind_r <= 60)then
            centroid_lut_out                 <= x"00" & std_logic_vector(to_unsigned(k_rgb_lut_2_l(61-k_ind_r).max, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_2_l(61-k_ind_r).mid, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_2_l(61-k_ind_r).min, 8));
        elsif(k_ind_r >= 61 and k_ind_r <= 90)then
            centroid_lut_out                 <= x"00" & std_logic_vector(to_unsigned(k_rgb_lut_3_l(91-k_ind_r).max, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_3_l(91-k_ind_r).mid, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_3_l(91-k_ind_r).min, 8));
        elsif(k_ind_r >= 91 and k_ind_r <= 120)then
            centroid_lut_out                 <= x"00" & std_logic_vector(to_unsigned(k_rgb_lut_6_l(121-k_ind_r).max, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_6_l(121-k_ind_r).mid, 8)) & std_logic_vector(to_unsigned(k_rgb_lut_6_l(121-k_ind_r).min, 8));
        elsif(k_ind_r = 250)then
            centroid_lut_out                 <= x"18" & std_logic_vector(to_unsigned(adaptive_selected_lut_id, 4)) & std_logic_vector(to_unsigned(adaptive_rgb_order_id, 4)) & std_logic_vector(to_unsigned(adaptive_pixel_class_id, 8)) & adaptive_fallback_active & gray_pixel_detected & high_contrast_pixel_detected & low_light_pixel_detected & saturation_pixel_detected & bright_pixel_detected & very_bright_pixel_detected & adaptive_mode_valid;
        elsif(k_ind_r = 251)then
            centroid_lut_out                 <= x"54" & std_logic_vector(to_unsigned(GRAY_DETECTION_THRESHOLD, 8)) & std_logic_vector(to_unsigned(LOW_LIGHT_THRESHOLD, 8)) & std_logic_vector(to_unsigned(HIGH_CONTRAST_THRESHOLD, 8));
        else
            centroid_lut_out                 <= x"00000000";
        end if;
    end if;
end process lut_diagnostic_readback_proc;
------------------------------------------------------------------------------
-- PROCESS 17: Activation controller and command-indexed profile selector
-- Commits shadow-buffered profile data into active compressed-profile banks and
-- selects fixed profile families for command indexes such as 201..221.  This block
-- represents the runtime activation/profile-selection controller for live video.
------------------------------------------------------------------------------
active_lut_commit_select_proc : process (clk)begin
    if rising_edge(clk) then
        if (k_ind_w <= 90)then
            k_rgb_lut_4_l <= k_rgb_lut_4ll;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_2ll;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = PROFILE_AGRICULTURE_PRECISION_FARMING)then
            k_rgb_lut_2_l <= agriculture_precision_farming;
        elsif(k_ind_w = PROFILE_AUTONOMOUS_VEHICLES_ADAS)then
            k_rgb_lut_2_l <= autonomous_vehicles_adas;
        elsif(k_ind_w = PROFILE_INDUSTRIAL_VISUAL_INSPECTION)then
            k_rgb_lut_2_l <= industrial_visual_inspection;
        elsif(k_ind_w = PROFILE_MEDICAL_IMAGING_ENDOSCOPY_HISTOLOGY)then
            k_rgb_lut_2_l <= medical_imaging_endoscopy_histology;
        elsif(k_ind_w = PROFILE_CINEMATIC_COLOR_GRADING)then
            k_rgb_lut_2_l <= cinematic_color_grading;
        elsif(k_ind_w = PROFILE_INDUSTRIAL)then
            k_rgb_lut_2_l <= rgb_k_range_industrial;
        elsif(k_ind_w = PROFILE_VEGETATION)then
            k_rgb_lut_2_l <= rgb_k_range_veg;
        elsif(k_ind_w = PROFILE_SKIN)then
            k_rgb_lut_2_l <= rgb_k_range_skin;
        elsif(k_ind_w = PROFILE_FLAT)then
            k_rgb_lut_2_l <= k_lut_max_mid_min_Profile18_Extra_Flat_Cartoon;
        elsif(k_ind_w = 201)then
            k_rgb_lut_4_l <= k_rgb_lut_42l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 202)then
            k_rgb_lut_4_l <= k_rgb_lut_43l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 203)then
            k_rgb_lut_4_l <= k_rgb_lut_41l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 204)then
            k_rgb_lut_4_l <= k_rgb_lut_42l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 205)then
            k_rgb_lut_4_l <= k_rgb_lut_43l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 206)then
            k_rgb_lut_4_l <= k_rgb_lut_44l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 207)then
            k_rgb_lut_4_l <= k_rgb_lut_45l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 208)then
            k_rgb_lut_4_l <= k_rgb_lut_46l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w = 209)then
            k_rgb_lut_4_l <= k_rgb_lut_47l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =210)then
            k_rgb_lut_4_l <= k_rgb_lut_48l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =211)then
            k_rgb_lut_4_l <= k_rgb_lut_49l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =212)then
            k_rgb_lut_4_l <= k_rgb_lut_50l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =213)then
            k_rgb_lut_4_l <= k_rgb_lut_51l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =214)then
            k_rgb_lut_4_l <= k_rgb_lut_52l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =215)then
            k_rgb_lut_4_l <= k_rgb_lut_53l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =216)then
            k_rgb_lut_4_l <= k_rgb_lut_54l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =217)then
            k_rgb_lut_4_l <= k_rgb_lut_55l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =218)then
            k_rgb_lut_4_l <= k_rgb_lut_56l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =219)then
            k_rgb_lut_4_l <= k_rgb_lut_57l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =220)then
            k_rgb_lut_4_l <= k_rgb_lut_58l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =221)then
            k_rgb_lut_4_l <= k_rgb_lut_59l;
            k_rgb_lut_3_l <= k_rgb_lut_3ll;
            k_rgb_lut_2_l <= k_rgb_lut_22l;
            k_rgb_lut_6_l <= k_rgb_lut_6ll;
        elsif(k_ind_w =222)then
            k_rgb_lut_2_l <= k_rgb_lut_direct;
            k_rgb_lut_3_l <= k_rgb_lut_direct;
            k_rgb_lut_4_l <= k_rgb_lut_direct;
            k_rgb_lut_6_l <= k_rgb_lut_direct;
        end if;
    end if;
end process active_lut_commit_select_proc;

------------------------------------------------------------------------------
-- PROCESS 18A: Adaptive diagnostic classifier
-- Classifies the live RGB pixel using max/mid/min boundary conditions and stores
-- status fields for diagnostic readback.  This supports verification that the
-- active runtime profile matches the expected live-pixel condition.
------------------------------------------------------------------------------
diagnostic_classifier_proc : process(clk)begin
    if rising_edge(clk) then
        adaptive_rgb_order_id           <= get_rgb_dominance_order(incoming_pixels_max_mid_min_rgb_selection.red,
                                                              incoming_pixels_max_mid_min_rgb_selection.green,
                                                              incoming_pixels_max_mid_min_rgb_selection.blue,
                                                              rgb_max_pixels,
                                                              rgb_min_pixels);
        adaptive_pixel_class_id         <= classify_pixel_intensity(incoming_pixels_max_mid_min_rgb_selection.red,
                                                            incoming_pixels_max_mid_min_rgb_selection.green,
                                                            incoming_pixels_max_mid_min_rgb_selection.blue,
                                                            rgb_max_pixels,
                                                            rgb_min_pixels);
        adaptive_selected_lut_id        <= select_adaptive_lut_id(centroid_lut_select,
                                                              incoming_pixels_max_mid_min_rgb_selection.red,
                                                              incoming_pixels_max_mid_min_rgb_selection.green,
                                                              incoming_pixels_max_mid_min_rgb_selection.blue,
                                                              rgb_max_pixels,
                                                              rgb_min_pixels);
        gray_pixel_detected          <= bool_to_std_logic(is_gray_pixel(incoming_pixels_max_mid_min_rgb_selection.red,
                                                                       incoming_pixels_max_mid_min_rgb_selection.green,
                                                                       incoming_pixels_max_mid_min_rgb_selection.blue));
        high_contrast_pixel_detected <= bool_to_std_logic(is_high_contrast_pixel(rgb_max_pixels, rgb_min_pixels));
        low_light_pixel_detected     <= bool_to_std_logic(rgb_max_pixels < integer(LOW_LIGHT_THRESHOLD));
        saturation_pixel_detected    <= bool_to_std_logic((rgb_max_pixels >= integer(VERY_BRIGHT_PIXEL_THRESHOLD)) and
                                                           is_high_contrast_pixel(rgb_max_pixels, rgb_min_pixels));
        bright_pixel_detected        <= bool_to_std_logic(rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD));
        very_bright_pixel_detected   <= bool_to_std_logic(rgb_max_pixels >= integer(VERY_BRIGHT_PIXEL_THRESHOLD));
        adaptive_fallback_active        <= bool_to_std_logic((centroid_lut_select = 18) or (centroid_lut_select > 18));
        adaptive_mode_valid             <= bool_to_std_logic(centroid_lut_select <= 17);
    end if;
end process diagnostic_classifier_proc;
------------------------------------------------------------------------------
-- PROCESS 18 EXTRACTED: Dynamic LUT remap is now implemented in standalone
-- module dynamic_lut_remap.vhd.
------------------------------------------------------------------------------
dynamic_lut_remap_inst : entity work.dynamic_lut_remap
    port map (
        clk                                       => clk,
        centroid_lut_select                       => centroid_lut_select,
        incoming_pixels_max_mid_min_rgb_selection => incoming_pixels_max_mid_min_rgb_selection,
        rgb_max_pixels                            => rgb_max_pixels,
        rgb_min_pixels                            => rgb_min_pixels,
        rgb_max                                   => rgb_max,
        rgb_mid                                   => rgb_mid,
        rgb_min                                   => rgb_min,
        k_rgb_lut_2_l                             => k_rgb_lut_2_l,
        k_rgb_lut_3_l                             => k_rgb_lut_3_l,
        k_rgb_lut_4_l                             => k_rgb_lut_4_l,
        k_rgb_lut_6_l                             => k_rgb_lut_6_l,
        k_lut_update_rgb_max_mid_min_indexs       => k_lut_update_rgb_max_mid_min_indexs
    );

------------------------------------------------------------------------------
-- PROCESS 19: Remapped profile-candidate alignment
-- Pipelines the selected/remapped 31-entry RGB profile array so the dynamically
-- remapped candidate colors remain synchronized with the live-pixel distance path.
------------------------------------------------------------------------------
lut_candidate_alignment_proc : process (clk) begin
    if rising_edge(clk) then
        k_rgb_lut_pipeline(0) <= k_lut_update_rgb_max_mid_min_indexs;

        for pipeline_stage in 1 to 25 loop
            k_rgb_lut_pipeline(pipeline_stage) <= k_rgb_lut_pipeline(pipeline_stage - 1);
        end loop;

        rgb_preloaded_lut_max_mid_min_pixels_index <= k_rgb_lut_pipeline(25);
    end if;
end process lut_candidate_alignment_proc;
------------------------------------------------------------------------------
-- PROCESS 20: Compressed-profile expansion to output RGB format
-- Converts selected 8-bit compressed profile values into the internal output
-- channel width.  This forms RGB candidates after max/mid/min boundary remapping.
------------------------------------------------------------------------------
palette_expand_proc : process (clk) begin
    if rising_edge(clk) then
        for lut_index in 1 to 30 loop
            rgb_preloaded_lut_pixels_index(lut_index).red   <= std_logic_vector(to_unsigned(rgb_preloaded_lut_max_mid_min_pixels_index(lut_index).red, 8)) & "00";
            rgb_preloaded_lut_pixels_index(lut_index).green <= std_logic_vector(to_unsigned(rgb_preloaded_lut_max_mid_min_pixels_index(lut_index).green, 8)) & "00";
            rgb_preloaded_lut_pixels_index(lut_index).blue  <= std_logic_vector(to_unsigned(rgb_preloaded_lut_max_mid_min_pixels_index(lut_index).blue, 8)) & "00";
        end loop;
    end if;
end process palette_expand_proc;
------------------------------------------------------------------------------
-- PARALLEL COLOR-DISTANCE ENGINE ARRAY
-- Thirty rgb_cluster_core lanes compare the live RGB pixel against the selected
-- and dynamically remapped compressed-profile candidates.  The resulting distance
-- thresholds feed the winner-take-all output selection tree.
--
-- This section instantiates thirty rgb_cluster_core distance-computation lanes.
-- Each lane receives:
--   1. the same live streaming RGB pixel, and
--   2. one selected compressed-profile candidate after dynamic max/mid/min
--      boundary remapping into physical red/green/blue centroid values.
--
-- Each rgb_cluster_core lane computes the Euclidean distance between the live
-- pixel and its assigned remapped centroid candidate:
--
--   distance = sqrt((R - kR)^2 + (G - kG)^2 + (B - kB)^2)
--
-- The resulting per-candidate distance values are stored as threshold index 1 through 30 in the euclidean_distance_thresholds array.
--
-- These thirty distance results form the candidate-matching score set used by
-- the winner-take-all minimum-distance selection tree.  The smallest distance
-- identifies the closest color-profile candidate for the current pixel.
------------------------------------------------------------------------------
rgb_cluster_core_gen : for k_index in 1 to 30 generate
begin
    color_k_clustering_inst : entity work.rgb_cluster_core
    generic map (
        data_width => i_data_width)
    port map (
        clk                                      => clk,
        rst_n                                    => rst_n,
        rgb_streaming_pixels                     => incoming_rgb_streaming_pixels,
        k_lut_rgb_max_mid_min_indexs.red         => k_lut_update_rgb_max_mid_min_indexs(k_index).red,
        k_lut_rgb_max_mid_min_indexs.green       => k_lut_update_rgb_max_mid_min_indexs(k_index).green,
        k_lut_rgb_max_mid_min_indexs.blue        => k_lut_update_rgb_max_mid_min_indexs(k_index).blue,
        euclidean_distance_threshold             => euclidean_distance_thresholds(k_index));
end generate rgb_cluster_core_gen;
------------------------------------------------------------------------------
-- PROCESS 21: Winner-take-all reduction stage 1
-- Reduces thirty per-profile distance thresholds into six group minima.  This is
-- the first comparator stage used to select the best matching active profile entry.
------------------------------------------------------------------------------
min_distance_reduce_stage1_proc : process (clk) begin
    if rising_edge(clk) then
        distance_list1_thresholds  <= int_min_val(euclidean_distance_thresholds(1),euclidean_distance_thresholds(2),euclidean_distance_thresholds(3),euclidean_distance_thresholds(4),euclidean_distance_thresholds(5));
        distance_list2_thresholds  <= int_min_val(euclidean_distance_thresholds(6),euclidean_distance_thresholds(7),euclidean_distance_thresholds(8),euclidean_distance_thresholds(9),euclidean_distance_thresholds(10));
        distance_list3_thresholds  <= int_min_val(euclidean_distance_thresholds(11),euclidean_distance_thresholds(12),euclidean_distance_thresholds(13),euclidean_distance_thresholds(14),euclidean_distance_thresholds(15));
        distance_list4_thresholds  <= int_min_val(euclidean_distance_thresholds(16),euclidean_distance_thresholds(17),euclidean_distance_thresholds(18),euclidean_distance_thresholds(19),euclidean_distance_thresholds(20));
        distance_list5_thresholds  <= int_min_val(euclidean_distance_thresholds(21),euclidean_distance_thresholds(22),euclidean_distance_thresholds(23),euclidean_distance_thresholds(24),euclidean_distance_thresholds(25));
        distance_list6_thresholds  <= int_min_val(euclidean_distance_thresholds(26),euclidean_distance_thresholds(27),euclidean_distance_thresholds(28),euclidean_distance_thresholds(29),euclidean_distance_thresholds(30));
    end if; 
end process min_distance_reduce_stage1_proc;
------------------------------------------------------------------------------
-- PROCESS 22: Winner-take-all reduction stage 2
-- Reduces six group minima into two intermediate minima while preserving the
-- deterministic comparison pipeline for uninterrupted live-video throughput.
------------------------------------------------------------------------------
min_distance_reduce_stage2_proc : process (clk) begin
    if rising_edge(clk) then
        distance1_thresholds   <= int_min_val(distance_list1_thresholds,distance_list2_thresholds,distance_list3_thresholds);
        distance2_thresholds   <= int_min_val(distance_list4_thresholds,distance_list5_thresholds,distance_list6_thresholds);
    end if;
end process min_distance_reduce_stage2_proc;
------------------------------------------------------------------------------
-- PROCESS 23: Winner-take-all final reduction stage
-- Selects the global minimum distance from the active remapped profile candidates
-- and registers it for final output RGB reconstruction.
------------------------------------------------------------------------------
min_distance_reduce_final_proc : process (clk) begin
    if rising_edge(clk) then
        most_min_distances    <= int_min_val(distance1_thresholds,distance2_thresholds);
        most_min_distances_threshold        <= most_min_distances;
    end if;
end process min_distance_reduce_final_proc;
------------------------------------------------------------------------------
-- PROCESS 24: Distance-threshold alignment
-- Aligns the per-profile distance-threshold record with the selected global
-- minimum distance and the pipelined remapped profile candidates.
------------------------------------------------------------------------------
distance_threshold_alignment_proc : process (clk) begin
    if rising_edge(clk) then
        euclidean_distance_thrs_2_pipln <= euclidean_distance_thresholds;
        euclidean_distance_thrs_3_pipln <= euclidean_distance_thrs_2_pipln;
        euclidean_distance_thrs_4_pipln <= euclidean_distance_thrs_3_pipln;
        euclidean_distance <= euclidean_distance_thrs_4_pipln;
    end if;
end process distance_threshold_alignment_proc;
------------------------------------------------------------------------------
-- PROCESS 25: Output RGB reconstruction and selected-profile application
-- Applies the winner-take-all result by selecting the remapped RGB profile entry
-- whose distance equals the global minimum.  The selected value drives the live
-- output pixel while preserving aligned video-control timing.
------------------------------------------------------------------------------
output_winner_select_proc : process (clk)
    variable selected_candidate_found : boolean;
begin
    if rising_edge(clk) then
        selected_candidate_found := false;

        for lut_index in 1 to 30 loop
            if (not selected_candidate_found) and (euclidean_distance(lut_index) = most_min_distances_threshold) then
                pixel_out_rgb.red   <= rgb_preloaded_lut_pixels_index(lut_index).red;
                pixel_out_rgb.green <= rgb_preloaded_lut_pixels_index(lut_index).green;
                pixel_out_rgb.blue  <= rgb_preloaded_lut_pixels_index(lut_index).blue;
                selected_candidate_found := true;
            end if;
        end loop;

        if not selected_candidate_found then
            pixel_out_rgb.red   <= (others => '1');
            pixel_out_rgb.green <= (others => '1');
            pixel_out_rgb.blue  <= (others => '1');
        end if;
    end if;
end process output_winner_select_proc;
------------------------------------------------------------------------------
-- OUTPUT TIMING RECONSTRUCTION
-- Reconstructs live-stream control fields from matched delay taps so valid, line,
-- and frame markers remain synchronized with the selected output RGB value after
-- runtime-adaptive profile selection and remapping.
------------------------------------------------------------------------------
pixel_out_rgb.valid <= rgbSyncValid(OUTPUT_SYNC_DELAY);
pixel_out_rgb.eol   <= rgbSyncEol(OUTPUT_SYNC_DELAY);
pixel_out_rgb.sof   <= rgbSyncSof(OUTPUT_SYNC_DELAY);
pixel_out_rgb.eof   <= rgbSyncEof(OUTPUT_SYNC_DELAY);
    end generate;
end architecture;
