----------------------------------------------------------------------------------
-- Company      : SA611982
-- Author       : Sakinder Ali
-- Create Date  : 04282019 [04-28-2019]
-- Devices      : FPGA-CPLD-ZYNQ-SOC
-- SA611982-MJ  : 3.1
-- SA611982-MN  : 1
-- Description  : [SA611982-3.1-1][03/07/2026]
-- Notes        : RGB K-Means Clustering Package
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package rgb_cluster_pkg is

    ------------------------------------------------------------------------------
    -- Streaming pixel channel (AXI-like)
    ------------------------------------------------------------------------------
    type channel is record
        valid : std_logic;                     -- Pixel valid
        sof   : std_logic;                     -- Start of frame
        eol   : std_logic;                     -- End of line
        eof   : std_logic;                     -- End of frame
        xcnt  : integer;                       -- X coordinate
        ycnt  : integer;                       -- Y coordinate
        red   : std_logic_vector(9 downto 0);  -- 10-bit red
        green : std_logic_vector(9 downto 0);  -- 10-bit green
        blue  : std_logic_vector(9 downto 0);  -- 10-bit blue
    end record;

    ------------------------------------------------------------------------------
    -- Default zero-valued channel used by simulation/testbench reset paths.
    ------------------------------------------------------------------------------
    constant CHANNEL_ZERO : channel := (
        valid => '0',
        sof   => '0',
        eol   => '0',
        eof   => '0',
        xcnt  => 0,
        ycnt  => 0,
        red   => (others => '0'),
        green => (others => '0'),
        blue  => (others => '0')
    );

    ------------------------------------------------------------------------------
    -- Internal integer channel (post-shift)
    ------------------------------------------------------------------------------
    type intChannel is record
        red   : natural;
        green : natural;
        blue  : natural;
        valid : std_logic;
    end record;

    ------------------------------------------------------------------------------
    -- Integer RGB record
    ------------------------------------------------------------------------------
    type int_rgb is record
        red : integer;
        green : integer;
        blue : integer;
    end record;

    ------------------------------------------------------------------------------
    -- LUT entry for centroid
    ------------------------------------------------------------------------------
    type k_lut is record
        red : natural;
        green : natural;
        blue : natural;
    end record;

    type rgb_k_lut is array (natural range <>) of k_lut;

    ------------------------------------------------------------------------------
    -- Range record for centroid grouping
    ------------------------------------------------------------------------------
    type k_range is record
        max : natural;
        mid : natural;
        min : natural;
    end record;

    type rgb_k_range is array (natural range <>) of k_range;

    ------------------------------------------------------------------------------
    -- Raw RGB values for centroid output
    ------------------------------------------------------------------------------
    type k_val is record
        red : std_logic_vector(9 downto 0);
        green : std_logic_vector(9 downto 0);
        blue : std_logic_vector(9 downto 0);
    end record;

    type k_val_rgb is array (natural range <>) of k_val;

    ------------------------------------------------------------------------------
    -- Threshold record (for multi-cluster engines)
    ------------------------------------------------------------------------------
    type thr_record is record
        threshold1  : integer; threshold2  : integer; threshold3  : integer;
        threshold4  : integer; threshold5  : integer; threshold6  : integer;
        threshold7  : integer; threshold8  : integer; threshold9  : integer;
        threshold10 : integer; threshold11 : integer; threshold12 : integer;
        threshold13 : integer; threshold14 : integer; threshold15 : integer;
        threshold16 : integer; threshold17 : integer; threshold18 : integer;
        threshold19 : integer; threshold20 : integer; threshold21 : integer;
        threshold22 : integer; threshold23 : integer; threshold24 : integer;
        threshold25 : integer; threshold26 : integer; threshold27 : integer;
        threshold28 : integer; threshold29 : integer; threshold30 : integer;
    end record;

    ------------------------------------------------------------------------------
    -- Pixel processing structure for Euclidean distance pipeline
    ------------------------------------------------------------------------------
    type s_pixel is record
        red_input_stream   : integer;                 -- Stage 0: R input
        green_input_stream : integer;                 -- Stage 0: G input
        blue_input_stream  : integer;                 -- Stage 0: B input

        red_diff           : integer;                 -- Stage 1: |R - kR|
        green_diff         : integer;                 -- Stage 1: |G - kG|
        blue_diff          : integer;                 -- Stage 1: |B - kB|

        red_diff_sqr       : integer;                 -- Stage 2: (R diff)^2
        green_diff_sqr     : integer;                 -- Stage 2: (G diff)^2
        blue_diff_sqr      : integer;                 -- Stage 2: (B diff)^2

        summed_per_rgb_differences_squared_pixel_channels : integer; -- Stage 3 sum

        sum                : std_logic_vector(31 downto 0); -- Stage 3 sum (SLV)
        radicand           : std_logic_vector(31 downto 0); -- Stage 4 input to sqrt
        root_out           : std_logic_vector(15 downto 0); -- Stage 4 sqrt output
        square_root_out    : integer;                        -- Stage 4 integer sqrt
    end record;

    ------------------------------------------------------------------------------
    -- Adaptive profile support constants and physical RGB order codes
    ------------------------------------------------------------------------------
    constant GRAY_DETECTION_THRESHOLD                  : natural := 6;
    constant LOW_LIGHT_THRESHOLD                       : natural := 85;
    constant NORMAL_BRIGHTNESS_THRESHOLD               : natural := 100;
    constant BRIGHT_PIXEL_THRESHOLD                    : natural := 170;
    constant VERY_BRIGHT_PIXEL_THRESHOLD               : natural := 210;
    constant HIGH_CONTRAST_THRESHOLD                   : natural := 100;
    constant NEAR_UNIFORM_THRESHOLD                    : natural := 20;
    constant DOMINANT_CHANNEL_SATURATION_REDUCTION     : natural := 16;

    constant RGB_ORDER_R_MAX_G_MIN                     : natural := 0;
    constant RGB_ORDER_R_MAX_B_MIN                     : natural := 1;
    constant RGB_ORDER_G_MAX_R_MIN                     : natural := 2;
    constant RGB_ORDER_G_MAX_B_MIN                     : natural := 3;
    constant RGB_ORDER_B_MAX_R_MIN                     : natural := 4;
    constant RGB_ORDER_B_MAX_G_MIN                     : natural := 5;

    ------------------------------------------------------------------------------
    -- Adaptive classification and dynamic max/mid/min remap helper functions
    ------------------------------------------------------------------------------
    function bool_to_std_logic(cond : boolean) return std_logic;
    function abs_channel_diff(a : integer; b : integer) return natural;
    function saturating_subtract(value_i : natural; amount_i : natural) return natural;
    function is_gray_pixel(red_i : natural; green_i : natural; blue_i : natural) return boolean;
    function is_high_contrast_pixel(max_i : integer; min_i : integer) return boolean;
    function get_rgb_dominance_order(
        red_i   : natural;
        green_i : natural;
        blue_i  : natural;
        max_i   : integer;
        min_i   : integer) return natural;
    function classify_pixel_intensity(
        red_i   : natural;
        green_i : natural;
        blue_i  : natural;
        max_i   : integer;
        min_i   : integer) return natural;
    function select_adaptive_lut_id(
        mode_i  : natural;
        red_i   : natural;
        green_i : natural;
        blue_i  : natural;
        max_i   : integer;
        min_i   : integer) return natural;
    function remap_max_mid_min_to_rgb(src_i : k_range; order_i : natural) return k_lut;
    function remap_neutral_lut_entry(src_i : k_range) return k_lut;
    function remap_saturation_control_entry(src_i : k_range; order_i : natural) return k_lut;

    ------------------------------------------------------------------------------
    -- Utility function:
    ------------------------------------------------------------------------------

    function int_min_val(l, m : integer)                            return integer;
    function int_min_val(l, m, r: integer)                          return integer;
    function int_min_val(l, m, r, f: integer)                       return integer;
    function int_min_val(l, m, r, f, e: integer)                    return integer;
    ------------------------------------------------------------------------------
    -- Component declarations
    ------------------------------------------------------------------------------
    component square_root is
        generic ( data_width : integer := 32 );
        port (
            clk         : in  std_logic;
            rst_n       : in  std_logic;
            radicand_in : in  std_logic_vector(data_width - 1 downto 0);
            root_out    : out std_logic_vector((data_width/2) - 1 downto 0)
        );
    end component;

    component rgb_cluster_core is
        generic ( data_width : integer );
        port (
            clk                          : in std_logic;
            rst_n                        : in std_logic;
            rgb_streaming_pixels         : in channel; -- Incoming pixel
            k_lut_rgb_max_mid_min_indexs : in int_rgb; -- Centroid (kR,kG,kB)
            euclidean_distance_threshold : out integer
        );
    end component;

end package rgb_cluster_pkg;

----------------------------------------------------------------------------------
-- PACKAGE BODY
----------------------------------------------------------------------------------
package body rgb_cluster_pkg is
    ------------------------------------------------------------------------------
    -- Utility conversion for diagnostic status flags.  Boolean classifier results
    -- are encoded as single-bit values for diagnostic readback words.
    ------------------------------------------------------------------------------
    function bool_to_std_logic(cond : boolean) return std_logic is
    begin
        if cond then
            return '1';
        else
            return '0';
        end if;
    end function;

    ------------------------------------------------------------------------------
    -- Channel-difference utility used by the RGB ordering and pixel-classifier
    -- logic to evaluate gray/uniform and high-spread color conditions.
    ------------------------------------------------------------------------------
    function abs_channel_diff(a : integer; b : integer) return natural is
    begin
        if a >= b then
            return natural(a - b);
        else
            return natural(b - a);
        end if;
    end function;

    ------------------------------------------------------------------------------
    -- Bounded arithmetic helper used by saturation-control profiles.  The function
    -- prevents underflow when reducing a dominant physical output channel.
    ------------------------------------------------------------------------------
    function saturating_subtract(value_i : natural; amount_i : natural) return natural is
    begin
        if value_i > amount_i then
            return value_i - amount_i;
        else
            return 0;
        end if;
    end function;

    ------------------------------------------------------------------------------
    -- Near-gray detector used by the adaptive profile selector.  It treats RGB
    -- channels within a small inter-channel boundary as a uniform/neutral pixel.
    ------------------------------------------------------------------------------
    function is_gray_pixel(red_i : natural; green_i : natural; blue_i : natural) return boolean is
    begin
        return (abs_channel_diff(integer(red_i), integer(green_i)) <= GRAY_DETECTION_THRESHOLD) and
               (abs_channel_diff(integer(red_i), integer(blue_i))  <= GRAY_DETECTION_THRESHOLD) and
               (abs_channel_diff(integer(green_i), integer(blue_i)) <= GRAY_DETECTION_THRESHOLD);
    end function;

    ------------------------------------------------------------------------------
    -- High-spread detector used by the adaptive profile selector.  It compares
    -- max-boundary and min-boundary channel values to identify strong separation.
    ------------------------------------------------------------------------------
    function is_high_contrast_pixel(max_i : integer; min_i : integer) return boolean is
    begin
        return (max_i >= min_i) and (abs_channel_diff(max_i, min_i) >= HIGH_CONTRAST_THRESHOLD);
    end function;

    ------------------------------------------------------------------------------
    -- Color ordering module helper.  It encodes which physical RGB channels hold
    -- the max-boundary, mid-boundary, and min-boundary positions for the pixel.
    ------------------------------------------------------------------------------
    function get_rgb_dominance_order(
        red_i   : natural;
        green_i : natural;
        blue_i  : natural;
        max_i   : integer;
        min_i   : integer) return natural is
    begin
        if (integer(red_i) = max_i) and (integer(green_i) = min_i) then
            return RGB_ORDER_R_MAX_G_MIN;
        elsif (integer(red_i) = max_i) and (integer(blue_i) = min_i) then
            return RGB_ORDER_R_MAX_B_MIN;
        elsif (integer(green_i) = max_i) and (integer(red_i) = min_i) then
            return RGB_ORDER_G_MAX_R_MIN;
        elsif (integer(green_i) = max_i) and (integer(blue_i) = min_i) then
            return RGB_ORDER_G_MAX_B_MIN;
        elsif (integer(blue_i) = max_i) and (integer(red_i) = min_i) then
            return RGB_ORDER_B_MAX_R_MIN;
        elsif (integer(blue_i) = max_i) and (integer(green_i) = min_i) then
            return RGB_ORDER_B_MAX_G_MIN;
        else
            -- Tie-safe deterministic default for equal-channel cases.  This keeps
            -- the dynamic remapping module stable for gray or near-gray pixels.
            return RGB_ORDER_R_MAX_B_MIN;
        end if;
    end function;

    ------------------------------------------------------------------------------
    -- Diagnostic pixel classifier.  The encoded class is reported through
    -- diagnostic readback to identify the runtime condition that selected a profile.
    ------------------------------------------------------------------------------
    function classify_pixel_intensity(
        red_i   : natural;
        green_i : natural;
        blue_i  : natural;
        max_i   : integer;
        min_i   : integer) return natural is
    begin
        if is_gray_pixel(red_i, green_i, blue_i) then
            return 1; -- gray/uniform pixel class for diagnostic readback
        elsif max_i < integer(LOW_LIGHT_THRESHOLD) then
            return 2; -- low-light pixel class for diagnostic readback
        elsif (max_i >= integer(VERY_BRIGHT_PIXEL_THRESHOLD)) and is_high_contrast_pixel(max_i, min_i) then
            return 6; -- saturated high-spread pixel class for diagnostic readback
        elsif max_i >= integer(VERY_BRIGHT_PIXEL_THRESHOLD) then
            return 4; -- very-bright pixel class for diagnostic readback
        elsif is_high_contrast_pixel(max_i, min_i) then
            return 5; -- high-contrast/high-spread pixel class for diagnostic readback
        elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
            return 3; -- bright pixel class for diagnostic readback
        else
            return 0; -- normal/medium pixel class for diagnostic readback
        end if;
    end function;

    ------------------------------------------------------------------------------
    -- Command-indexed adaptive profile selector.  The selected profile ID is
    -- derived from centroid_lut_select mode plus live-pixel boundary conditions.
    ------------------------------------------------------------------------------
    function select_adaptive_lut_id(
        mode_i  : natural;
        red_i   : natural;
        green_i : natural;
        blue_i  : natural;
        max_i   : integer;
        min_i   : integer) return natural is
    begin
        case mode_i is
            when 0 =>
                if is_gray_pixel(red_i, green_i, blue_i) then
                    return 0;
                elsif is_high_contrast_pixel(max_i, min_i) then
                    return 1;
                elsif max_i >= integer(NORMAL_BRIGHTNESS_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 1 =>
                if is_gray_pixel(red_i, green_i, blue_i) then
                    return 0;
                elsif max_i >= integer(NORMAL_BRIGHTNESS_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 2 | 3 | 4 =>
                if max_i >= integer(NORMAL_BRIGHTNESS_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 5 =>
                if max_i >= integer(VERY_BRIGHT_PIXEL_THRESHOLD) then
                    return 6;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 6 | 7 =>
                if max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 8 =>
                if is_gray_pixel(red_i, green_i, blue_i) then
                    return 0;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 9 => -- command-indexed low-light profile selection
                if max_i < integer(LOW_LIGHT_THRESHOLD) then
                    return 2;
                elsif is_gray_pixel(red_i, green_i, blue_i) then
                    return 0;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                else
                    return 4;
                end if;
            when 10 => -- command-indexed high-contrast profile selection
                if is_high_contrast_pixel(max_i, min_i) then
                    return 1;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 11 => -- command-indexed saturation-control profile selection
                if (max_i >= integer(VERY_BRIGHT_PIXEL_THRESHOLD)) and is_high_contrast_pixel(max_i, min_i) then
                    return 6;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 12 => -- command-indexed gray/uniformity profile selection
                if is_gray_pixel(red_i, green_i, blue_i) or (abs_channel_diff(max_i, min_i) <= NEAR_UNIFORM_THRESHOLD) then
                    return 0;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 13 => -- command-indexed warm-color profile selection
                if (integer(red_i) = max_i) and (red_i >= green_i) and (green_i >= blue_i) then
                    if max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                        return 3;
                    else
                        return 4;
                    end if;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 14 => -- command-indexed high-spread profile selection
                if is_high_contrast_pixel(max_i, min_i) then
                    return 1;
                elsif max_i >= integer(BRIGHT_PIXEL_THRESHOLD) then
                    return 3;
                elsif max_i >= integer(LOW_LIGHT_THRESHOLD) then
                    return 4;
                else
                    return 2;
                end if;
            when 15 =>
                return 4; -- known-safe fallback profile ID
            when others =>
                return 4; -- undefined command index falls back to known-safe profile ID
        end case;
    end function;

    ------------------------------------------------------------------------------
    -- Dynamic channel remapping helper.
    --
    -- Converts one compressed role-based palette entry into a physical RGB entry.
    -- The compressed entry is stored as:
    --   src_i.max = value for the dominant channel
    --   src_i.mid = value for the middle channel
    --   src_i.min = value for the weakest channel
    --
    -- The order_i code is derived from the live pixel channel ranking.  It tells
    -- the helper which physical wire owns each role for the current pixel.
    --
    -- Example:
    --   compressed profile: max=240, mid=180, min=40
    --   pixel order:        R=max, B=mid, G=min
    --   remapped output:    red=240, green=40, blue=180
    --
    -- This preserves color shape because the dominant/secondary/weak relationship
    -- stays the same even when the physical dominant channel changes.
    ------------------------------------------------------------------------------
    function remap_max_mid_min_to_rgb(src_i : k_range; order_i : natural) return k_lut is
        variable dst_v : k_lut;
    begin
        case order_i is
            when RGB_ORDER_R_MAX_G_MIN =>
                dst_v.red   := src_i.max;
                dst_v.green := src_i.min;
                dst_v.blue  := src_i.mid;
            when RGB_ORDER_R_MAX_B_MIN =>
                dst_v.red   := src_i.max;
                dst_v.green := src_i.mid;
                dst_v.blue  := src_i.min;
            when RGB_ORDER_G_MAX_R_MIN =>
                dst_v.red   := src_i.min;
                dst_v.green := src_i.max;
                dst_v.blue  := src_i.mid;
            when RGB_ORDER_G_MAX_B_MIN =>
                dst_v.red   := src_i.mid;
                dst_v.green := src_i.max;
                dst_v.blue  := src_i.min;
            when RGB_ORDER_B_MAX_R_MIN =>
                dst_v.red   := src_i.min;
                dst_v.green := src_i.mid;
                dst_v.blue  := src_i.max;
            when RGB_ORDER_B_MAX_G_MIN =>
                dst_v.red   := src_i.mid;
                dst_v.green := src_i.min;
                dst_v.blue  := src_i.max;
            when others =>
                dst_v.red   := src_i.max;
                dst_v.green := src_i.mid;
                dst_v.blue  := src_i.min;
        end case;
        return dst_v;
    end function;

    ------------------------------------------------------------------------------
    -- Neutral-profile remapping helper.  Used for gray/uniform pixels where a
    -- stable deterministic mapping is preferred over aggressive color adaptation.
    ------------------------------------------------------------------------------
    function remap_neutral_lut_entry(src_i : k_range) return k_lut is
        variable dst_v : k_lut;
    begin
        -- Preserve deterministic neutral mapping for gray/uniform pixels while using
        -- compressed max/mid/min boundary storage.
        dst_v.red   := src_i.max;
        dst_v.green := src_i.min;
        dst_v.blue  := src_i.mid;
        return dst_v;
    end function;

    ------------------------------------------------------------------------------
    -- Saturation-control remapping helper.  It first performs max/mid/min-to-RGB
    -- remapping, then reduces only the dominant physical output channel.
    ------------------------------------------------------------------------------
    function remap_saturation_control_entry(src_i : k_range; order_i : natural) return k_lut is
        variable dst_v : k_lut;
    begin
        dst_v := remap_max_mid_min_to_rgb(src_i, order_i);
        -- Reduce only the physical channel that owns the max-boundary position.
        -- This preserves compressed-profile shape while limiting saturation.
        case order_i is
            when RGB_ORDER_R_MAX_G_MIN | RGB_ORDER_R_MAX_B_MIN =>
                dst_v.red := saturating_subtract(dst_v.red, DOMINANT_CHANNEL_SATURATION_REDUCTION);
            when RGB_ORDER_G_MAX_R_MIN | RGB_ORDER_G_MAX_B_MIN =>
                dst_v.green := saturating_subtract(dst_v.green, DOMINANT_CHANNEL_SATURATION_REDUCTION);
            when RGB_ORDER_B_MAX_R_MIN | RGB_ORDER_B_MAX_G_MIN =>
                dst_v.blue := saturating_subtract(dst_v.blue, DOMINANT_CHANNEL_SATURATION_REDUCTION);
            when others =>
                null;
        end case;
        return dst_v;
    end function;

    function int_min_val(l, m: integer) return integer is
    begin
       if l <= m then
           return l;
       else
           return m;
       end if;
    end;
    
    function int_min_val(l, m, r: integer) return integer is
    begin
       if l <= r and l <= m then
           return l;
       elsif m <= l and m <= r then
           return m;
       else
           return r;
       end if;
    end;
    
    function int_min_val(l, m, r, f : integer) return integer is
    begin
       if l <= r and l <= m and l <= f then
           return l;
       elsif m <= l and m <= r and m <= f then
           return m;
       elsif r <= l and r <= m and r <= f then
           return r;
       else
           return f;
       end if;
    end;
    
    function int_min_val(l, m, r, f, e : integer) return integer is
    begin
       if l <= r and l <= m and l <= e and l <= f then
           return l;
       elsif m <= l and m <= r and m <= e and m <= f then
           return m;
       elsif r <= l and r <= m and r <= e and r <= f then
           return r;
       elsif f <= l and f <= m and f <= e and f <= r then
           return f;
       else
           return e;
       end if;
    end;
end package body rgb_cluster_pkg;
