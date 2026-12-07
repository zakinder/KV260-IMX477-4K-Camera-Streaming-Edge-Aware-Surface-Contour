----------------------------------------------------------------------------------
-- Company      : SA611982
-- Author       : Sakinder Ali
-- Description  : Standalone dynamic LUT remap module extracted from rgb_kmeans_cluster_engine
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_k_range_lut_pkg.all;

entity dynamic_lut_remap is
    port (
        clk                                       : in  std_logic;
        centroid_lut_select                       : in  natural;
        incoming_pixels_max_mid_min_rgb_selection : in  intChannel;
        rgb_max_pixels                            : in  integer;
        rgb_min_pixels                            : in  integer;
        rgb_max                                   : in  integer;
        rgb_mid                                   : in  integer;
        rgb_min                                   : in  integer;
        k_rgb_lut_2_l                             : in  rgb_k_range(0 to 30);
        k_rgb_lut_3_l                             : in  rgb_k_range(0 to 30);
        k_rgb_lut_4_l                             : in  rgb_k_range(0 to 30);
        k_rgb_lut_6_l                             : in  rgb_k_range(0 to 30);
        k_lut_update_rgb_max_mid_min_indexs       : out rgb_k_lut(0 to 30)
    );
end entity dynamic_lut_remap;

architecture rtl of dynamic_lut_remap is



begin
------------------------------------------------------------------------------
-- PROCESS 18: Dynamic channel remapping and adaptive profile selection
--
-- This process uses the per-pixel channel order detected upstream by PROCESS 08,
-- PROCESS 09, and PROCESS 10.  It is the main max/mid/min-to-RGB steering stage,
-- but it should not be described as the only channel-order detector.
--
-- Upstream detection flow:
--   * PROCESS 08 detects the strongest channel value as rgb_max_pixels.
--   * PROCESS 09 detects the weakest channel value as rgb_min_pixels.
--   * PROCESS 10 resolves the complete Max/Mid/Min role assignment.
--
-- Per-pixel remapping flow:
--   1. Analyze the incoming RGB channel magnitudes.
--   2. Determine which physical channel is Max, Mid, and Min.
--   3. Encode the result as one of six RGB order orientations:
--        R=max, G=min, B=mid
--        R=max, B=min, G=mid
--        G=max, R=min, B=mid
--        G=max, B=min, R=mid
--        B=max, R=min, G=mid
--        B=max, G=min, R=mid
--   4. Select the active compressed profile bank using centroid_lut_select and
--      the current live-pixel condition.
--   5. Route stored max-boundary, mid-boundary, and min-boundary values into the
--      correct physical Red, Green, and Blue candidate fields.
--
-- Example:
--   Incoming pixel: R=180, G=70, B=120
--   Detected order: Max=R, Mid=B, Min=G
--   Compressed profile: max-boundary=240, mid-boundary=180, min-boundary=40
--   Remapped RGB candidate: R=240, G=40, B=180
--
-- This happens per pixel at runtime.  The compressed profile is role-based, not
-- fixed-RGB.  Therefore the same palette entry can be reused across red-, green-,
-- and blue-dominant orientations while preserving palette behavior, color shape,
-- and saturation spacing.
--
-- Claim-aligned functions inside this process:
--   * receives centroid_lut_select as a profile command index
--   * selects active compressed profile data for the current live-pixel condition
--   * performs gray/uniform and high-spread classification for adaptive selection
--   * remaps all 31 compressed profile entries into physical RGB candidates
------------------------------------------------------------------------------
dynamic_lut_remap_proc : process (clk)
    variable current_rgb_order : natural;
    variable lut_tuple_max_v  : natural;
    variable lut_tuple_mid_v  : natural;
    variable lut_tuple_min_v  : natural;
begin
    if rising_edge(clk) then
        current_rgb_order := get_rgb_dominance_order(incoming_pixels_max_mid_min_rgb_selection.red,
                                           incoming_pixels_max_mid_min_rgb_selection.green,
                                           incoming_pixels_max_mid_min_rgb_selection.blue,
                                           rgb_max_pixels,
                                           rgb_min_pixels);
        if (centroid_lut_select   = 0)then
            ----------------------------------------------------------------------------------
            if ((abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.green) <= 6) and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6)) or (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6 and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.green) <= 6)) or (abs(incoming_pixels_max_mid_min_rgb_selection.green - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6  and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6))then
              for i in 0 to 30 loop
                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_0_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_0_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_0_l(i).mid;
              end loop;
            elsif (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (rgb_max_pixels - rgb_min_pixels >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                      for i in 0 to 30 loop
                        k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_1_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_1_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_1_l(i).mid;
                      end loop;
                    else
                      for i in 0 to 30 loop
                        k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_1_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_1_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_1_l(i).min;
                      end loop;
                    end if;
                elsif (incoming_pixels_max_mid_min_rgb_selection.red >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                      for i in 0 to 30 loop
                        k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                      end loop;
                    else
                      for i in 0 to 30 loop
                        k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                      end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    end if;                                                        
                end if;
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if (rgb_max_pixels - rgb_min_pixels >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_1_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_1_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_1_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_1_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_1_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_1_l(i).min;
                          end loop;
                    end if;
                elsif(incoming_pixels_max_mid_min_rgb_selection.green >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                          end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    end if;                                                        
                end if;  
            else
                if (rgb_max_pixels - rgb_min_pixels >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_1_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_1_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_1_l(i).max;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_1_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_1_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_1_l(i).max;
                          end loop;
                    end if;
                elsif(incoming_pixels_max_mid_min_rgb_selection.blue >= 100) then
                        if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                          end loop;
                        else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                          end loop;
                        end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 1) then
            ----------------------------------------------------------------------------------
            if ((abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.green) <= 6) and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6)) or (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6 and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.green) <= 6)) or (abs(incoming_pixels_max_mid_min_rgb_selection.green - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6  and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6))then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_0_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_0_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_0_l(i).mid;
                end loop;
            -- Dynamic remap branch: red channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                        end loop;
                    end if;                                                        
                end if;
            -- Dynamic remap branch: green channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                          end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    end if;                                                        
                end if;
            else
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 2) then
            ----------------------------------------------------------------------------------
			---
			--- RED  = MAX
            if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).min;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).min;
                        end loop;
                    end if;                                                        
                end if;
			---
			--- GREEN  = MAX
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).min;
                          end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    end if;                                                        
                end if;
            else
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 3) then
            ----------------------------------------------------------------------------------
            if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    end if;                                                        
                end if;
            -- Dynamic remap branch: green channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).min;
                          end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    end if;                                                        
                end if;
            else
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_4_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).min;   
							k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   
							k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 4) then
            ----------------------------------------------------------------------------------
            if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    end if;                                                        
                end if;
            -- Dynamic remap branch: green channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                          end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                          end loop;
                    end if;                                                        
                end if;
            else
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 100) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    end if;
                else
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 5) then
            ----------------------------------------------------------------------------------
            if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 210) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_6_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_6_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_6_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_6_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_6_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_6_l(i).mid;
                        end loop;
                    end if;
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 170) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                end if;
            -- Dynamic remap branch: green channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 210) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_6_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_6_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_6_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_6_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_6_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_6_l(i).mid;
                          end loop;
                    end if;
                elsif(incoming_pixels_max_mid_min_rgb_selection.green >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    end if;                                                        
                end if;
            else
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 210) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_6_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_6_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_6_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_6_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_6_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_6_l(i).max;
                        end loop;
                    end if;
                elsif(incoming_pixels_max_mid_min_rgb_selection.blue >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 6) then
            ----------------------------------------------------------------------------------
            if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 170) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                end if;
            -- Dynamic remap branch: green channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    end if;                                                        
                end if;
            else
            ----------------------------------------------------------------------------------
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                        end loop;
                    else
                        if ((abs(rgb_max - rgb_mid) <= 20) or (abs(rgb_max - rgb_min) <= 20))then
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).min;
                            end loop;
                        else
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                            end loop;
                        end if;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    else
                        if ((abs(rgb_max - rgb_mid) <= 40) or (abs(rgb_max - rgb_min) <= 40))then
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                            end loop;
                        else
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                            end loop;
                        end if;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                        if ((abs(rgb_max - rgb_mid) <= 8) or (abs(rgb_max - rgb_min) <= 8))then
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  abs(k_rgb_lut_2_l(i).mid - 30);   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                            end loop;
                        else
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                            end loop;
                        end if;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 7) then
            ----------------------------------------------------------------------------------
            -- Dynamic remap branch: red channel owns the max-boundary value.
            if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 170) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).min;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).min;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                end if;
            ----------------------------------------------------------------------------------
            -- Dynamic remap branch: green channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    end if;                                                        
                end if;
            else
            ----------------------------------------------------------------------------------
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                        end loop;
                    else
                        if ((abs(rgb_max - rgb_mid) <= 20) or (abs(rgb_max - rgb_min) <= 20))then
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).min;
                            end loop;
                        else
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                            end loop;
                        end if;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    else
                        if ((abs(rgb_max - rgb_mid) <= 40) or (abs(rgb_max - rgb_min) <= 40))then
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).min;
                            end loop;
                        else
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                            end loop;
                        end if;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                        if ((abs(rgb_max - rgb_mid) <= 8) or (abs(rgb_max - rgb_min) <= 8))then
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  abs(k_rgb_lut_2_l(i).mid - 30);   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).min;
                            end loop;
                        else
                            for i in 0 to 30 loop
                                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                            end loop;
                        end if;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 8) then
            ----------------------------------------------------------------------------------
            if ((abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.green) <= 6) and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6)) or (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6 and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.green) <= 6)) or (abs(incoming_pixels_max_mid_min_rgb_selection.green - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6  and (abs(incoming_pixels_max_mid_min_rgb_selection.red - incoming_pixels_max_mid_min_rgb_selection.blue) <= 6))then
              for i in 0 to 30 loop
                k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_0_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_0_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_0_l(i).mid;
              end loop;
            ----------------------------------------------------------------------------------
            elsif(incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red >= 170) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                end if;
            -- Dynamic remap branch: green channel owns the max-boundary value.
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if(incoming_pixels_max_mid_min_rgb_selection.green >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).mid;
                          end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).max;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).mid;
                          end loop;
                    end if;                                                        
                end if;
            else
            -- Dynamic remap branch: blue channel owns the max-boundary value.
                if(incoming_pixels_max_mid_min_rgb_selection.blue >= 170) then
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_3_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_3_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_3_l(i).max;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                elsif(incoming_pixels_max_mid_min_rgb_selection.red >= 85) then
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    else
                        for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_4_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_4_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_4_l(i).max;
                        end loop;
                    end if;
                    ----------------------------------------------------------------------------------
                else
                    ----------------------------------------------------------------------------------
                    if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    else
                          for i in 0 to 30 loop
                            k_lut_update_rgb_max_mid_min_indexs(i).red <=   k_rgb_lut_2_l(i).min;   k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   k_lut_update_rgb_max_mid_min_indexs(i).blue <=  k_rgb_lut_2_l(i).max;
                          end loop;
                    end if;                                                        
                end if;                                                            
            end if;
            ----------------------------------------------------------------------------------
        elsif(centroid_lut_select = 9) then
            ------------------------------------------------------------------
            -- MODE 9: Command-indexed low-light profile
            -- Selects a conservative compressed profile for dark live pixels,
            -- while neutral/gray pixels remain on a stable neutral profile.
            ------------------------------------------------------------------
            if (rgb_max_pixels < integer(LOW_LIGHT_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_2_l(i), current_rgb_order);
                end loop;
            elsif is_gray_pixel(incoming_pixels_max_mid_min_rgb_selection.red, incoming_pixels_max_mid_min_rgb_selection.green, incoming_pixels_max_mid_min_rgb_selection.blue) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_neutral_lut_entry(k_rgb_lut_0_l(i));
                end loop;
            elsif (rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_3_l(i), current_rgb_order);
                end loop;
            else
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
                end loop;
            end if;
        elsif(centroid_lut_select = 10) then
            ------------------------------------------------------------------
            -- MODE 10: Command-indexed high-contrast profile
            -- Selects a high-spread compressed profile when the max-boundary to
            -- min-boundary separation indicates strong color contrast.
            ------------------------------------------------------------------
            if is_high_contrast_pixel(rgb_max_pixels, rgb_min_pixels) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_1_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_3_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(LOW_LIGHT_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
                end loop;
            else
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_2_l(i), current_rgb_order);
                end loop;
            end if;
        elsif(centroid_lut_select = 11) then
            ------------------------------------------------------------------
            -- MODE 11: Command-indexed saturation-control profile
            -- Selects a saturation-control compressed profile for very bright,
            -- high-spread pixels and limits only the max-boundary output channel.
            ------------------------------------------------------------------
            if (rgb_max_pixels >= integer(VERY_BRIGHT_PIXEL_THRESHOLD)) and is_high_contrast_pixel(rgb_max_pixels, rgb_min_pixels) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_saturation_control_entry(k_rgb_lut_6_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_3_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(LOW_LIGHT_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
                end loop;
            else
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_2_l(i), current_rgb_order);
                end loop;
            end if;
        elsif(centroid_lut_select = 12) then
            ------------------------------------------------------------------
            -- MODE 12: Command-indexed gray/uniformity profile
            -- Treats true-gray and near-uniform live pixels as neutral so the
            -- active profile does not oscillate when RGB channels are close.
            ------------------------------------------------------------------
            if is_gray_pixel(incoming_pixels_max_mid_min_rgb_selection.red, incoming_pixels_max_mid_min_rgb_selection.green, incoming_pixels_max_mid_min_rgb_selection.blue) or
               (abs_channel_diff(rgb_max_pixels, rgb_min_pixels) <= NEAR_UNIFORM_THRESHOLD) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_neutral_lut_entry(k_rgb_lut_0_l(i));
                end loop;
            elsif (rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_3_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(LOW_LIGHT_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
                end loop;
            else
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_2_l(i), current_rgb_order);
                end loop;
            end if;
        elsif(centroid_lut_select = 13) then
            ------------------------------------------------------------------
            -- MODE 13: Command-indexed warm-color profile
            -- Preserves warm-color ordering, typically red=max-boundary with
            -- green as mid-boundary and blue as min-boundary.
            ------------------------------------------------------------------
            if (incoming_pixels_max_mid_min_rgb_selection.red >= incoming_pixels_max_mid_min_rgb_selection.green) and
               (incoming_pixels_max_mid_min_rgb_selection.green >= incoming_pixels_max_mid_min_rgb_selection.blue) and
               (integer(incoming_pixels_max_mid_min_rgb_selection.red) = rgb_max_pixels) then
                if (rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD)) then
                    for i in 0 to 30 loop
                        k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_3_l(i), current_rgb_order);
                    end loop;
                else
                    for i in 0 to 30 loop
                        k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
                    end loop;
                end if;
            elsif (rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_3_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(LOW_LIGHT_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
                end loop;
            else
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_2_l(i), current_rgb_order);
                end loop;
            end if;
        elsif(centroid_lut_select = 14) then
            ------------------------------------------------------------------
            -- MODE 14: Command-indexed high-spread/color-edge profile
            -- Selects a high-spread compressed profile when boundary separation
            -- suggests a strong color edge; otherwise uses normal brightness bands.
            ------------------------------------------------------------------
            if is_high_contrast_pixel(rgb_max_pixels, rgb_min_pixels) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_1_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(BRIGHT_PIXEL_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_3_l(i), current_rgb_order);
                end loop;
            elsif (rgb_max_pixels >= integer(LOW_LIGHT_THRESHOLD)) then
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
                end loop;
            else
                for i in 0 to 30 loop
                    k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_2_l(i), current_rgb_order);
                end loop;
            end if;
        elsif(centroid_lut_select = 15) then
            ------------------------------------------------------------------
            -- MODE 15: Known-safe fallback profile
            -- Forces a verified compressed profile while preserving current
            -- physical max/mid/min channel ordering for deterministic bring-up.
            ------------------------------------------------------------------
            for i in 0 to 30 loop
                k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
            end loop;
       elsif(centroid_lut_select = 16) then
         ------------------------------------------------------------------
         -- MODE 16: RGB Direct MAX|MID|MIN ASSIGNMENTS
         ------------------------------------------------------------------
            for i in 0 to 30 loop
				k_lut_update_rgb_max_mid_min_indexs(i).red   <=  k_rgb_lut_2_l(i).max;   
				k_lut_update_rgb_max_mid_min_indexs(i).green <=  k_rgb_lut_2_l(i).mid;   
				k_lut_update_rgb_max_mid_min_indexs(i).blue  <=  k_rgb_lut_2_l(i).min;
            end loop;
       elsif(centroid_lut_select = 17) then
         ------------------------------------------------------------------------------
		 -- MODE 17: Tuple-Sorted Adaptive RGB Remap
		 -- Based on the behavior, centroid_lut_select = 17 is best understood a color strength shape.
         -- Each LUT tuple is sorted
         -- directly inside the for-loop before assigning the sorted MAX/MID/MIN values
         -- into the physical RGB channel order.
         -- k_rgb_lut_2_l(i) is stored as three positional tuple values.
         ------------------------------------------------------------------------------
            if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
                    -- Incoming orientation: R=MAX, G=MIN, B=MID
                    for i in 0 to 30 loop
                        -- Locate LUT tuple MAX.
                        if ((k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_max_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MIN.
                        if ((k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_min_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MID by subtraction.
                        lut_tuple_mid_v := (k_rgb_lut_2_l(i).max +
                                            k_rgb_lut_2_l(i).mid +
                                            k_rgb_lut_2_l(i).min) -
                                           lut_tuple_max_v - lut_tuple_min_v;

                        k_lut_update_rgb_max_mid_min_indexs(i).red   <= lut_tuple_max_v; -- ASSIGN LUT MAX TO RED
                        k_lut_update_rgb_max_mid_min_indexs(i).green <= lut_tuple_min_v; -- ASSIGN LUT MIN TO GREEN
                        k_lut_update_rgb_max_mid_min_indexs(i).blue  <= lut_tuple_mid_v; -- ASSIGN LUT MID TO BLUE
                    end loop;
                else
                    -- Incoming orientation: R=MAX, G=MID, B=MIN
                    for i in 0 to 30 loop
                        -- Locate LUT tuple MAX.
                        if ((k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_max_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MIN.
                        if ((k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_min_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MID by subtraction.
                        lut_tuple_mid_v := (k_rgb_lut_2_l(i).max +
                                            k_rgb_lut_2_l(i).mid +
                                            k_rgb_lut_2_l(i).min) -
                                           lut_tuple_max_v - lut_tuple_min_v;

                        k_lut_update_rgb_max_mid_min_indexs(i).red   <= lut_tuple_max_v; -- ASSIGN LUT MAX TO RED
                        k_lut_update_rgb_max_mid_min_indexs(i).green <= lut_tuple_mid_v; -- ASSIGN LUT MID TO GREEN
                        k_lut_update_rgb_max_mid_min_indexs(i).blue  <= lut_tuple_min_v; -- ASSIGN LUT MIN TO BLUE
                    end loop;
                end if;
            elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
                if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                    -- Incoming orientation: G=MAX, R=MIN, B=MID
                    for i in 0 to 30 loop
                        -- Locate LUT tuple MAX.
                        if ((k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_max_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MIN.
                        if ((k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_min_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MID by subtraction.
                        lut_tuple_mid_v := (k_rgb_lut_2_l(i).max +
                                            k_rgb_lut_2_l(i).mid +
                                            k_rgb_lut_2_l(i).min) -
                                           lut_tuple_max_v - lut_tuple_min_v;

                        k_lut_update_rgb_max_mid_min_indexs(i).red   <= lut_tuple_min_v; -- ASSIGN LUT MIN TO RED
                        k_lut_update_rgb_max_mid_min_indexs(i).green <= lut_tuple_max_v; -- ASSIGN LUT MAX TO GREEN
                        k_lut_update_rgb_max_mid_min_indexs(i).blue  <= lut_tuple_mid_v; -- ASSIGN LUT MID TO BLUE
                    end loop;
                else
                    -- Incoming orientation: G=MAX, R=MID, B=MIN
                    for i in 0 to 30 loop
                        -- Locate LUT tuple MAX.
                        if ((k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_max_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MIN.
                        if ((k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_min_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MID by subtraction.
                        lut_tuple_mid_v := (k_rgb_lut_2_l(i).max +
                                            k_rgb_lut_2_l(i).mid +
                                            k_rgb_lut_2_l(i).min) -
                                           lut_tuple_max_v - lut_tuple_min_v;

                        k_lut_update_rgb_max_mid_min_indexs(i).red   <= lut_tuple_mid_v; -- ASSIGN LUT MID TO RED
                        k_lut_update_rgb_max_mid_min_indexs(i).green <= lut_tuple_max_v; -- ASSIGN LUT MAX TO GREEN
                        k_lut_update_rgb_max_mid_min_indexs(i).blue  <= lut_tuple_min_v; -- ASSIGN LUT MIN TO BLUE
                    end loop;
                end if;
            else
                if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
                    -- Incoming orientation: B=MAX, R=MIN, G=MID
                    for i in 0 to 30 loop
                        -- Locate LUT tuple MAX.
                        if ((k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_max_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MIN.
                        if ((k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_min_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MID by subtraction.
                        lut_tuple_mid_v := (k_rgb_lut_2_l(i).max +
                                            k_rgb_lut_2_l(i).mid +
                                            k_rgb_lut_2_l(i).min) -
                                           lut_tuple_max_v - lut_tuple_min_v;

                        k_lut_update_rgb_max_mid_min_indexs(i).red   <= lut_tuple_min_v; -- ASSIGN LUT MIN TO RED
                        k_lut_update_rgb_max_mid_min_indexs(i).green <= lut_tuple_mid_v; -- ASSIGN LUT MID TO GREEN
                        k_lut_update_rgb_max_mid_min_indexs(i).blue  <= lut_tuple_max_v; -- ASSIGN LUT MAX TO BLUE
                    end loop;
                else
                    -- Incoming orientation: B=MAX, R=MID, G=MIN
                    for i in 0 to 30 loop
                        -- Locate LUT tuple MAX.
                        if ((k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid >= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_max_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_max_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MIN.
                        if ((k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).mid) and
                            (k_rgb_lut_2_l(i).max <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).max;
                        elsif ((k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).max) and
                               (k_rgb_lut_2_l(i).mid <= k_rgb_lut_2_l(i).min)) then
                            lut_tuple_min_v := k_rgb_lut_2_l(i).mid;
                        else
                            lut_tuple_min_v := k_rgb_lut_2_l(i).min;
                        end if;

                        -- Locate LUT tuple MID by subtraction.
                        lut_tuple_mid_v := (k_rgb_lut_2_l(i).max +
                                            k_rgb_lut_2_l(i).mid +
                                            k_rgb_lut_2_l(i).min) -
                                           lut_tuple_max_v - lut_tuple_min_v;

                        k_lut_update_rgb_max_mid_min_indexs(i).red   <= lut_tuple_mid_v; -- ASSIGN LUT MID TO RED
                        k_lut_update_rgb_max_mid_min_indexs(i).green <= lut_tuple_min_v; -- ASSIGN LUT MIN TO GREEN
                        k_lut_update_rgb_max_mid_min_indexs(i).blue  <= lut_tuple_max_v; -- ASSIGN LUT MAX TO BLUE
                    end loop;
                end if;
            end if;
       elsif(centroid_lut_select = 18) then

			if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_max_pixels) then
				if (incoming_pixels_max_mid_min_rgb_selection.green = rgb_min_pixels) then
					for i in 0 to 30 loop
						k_lut_update_rgb_max_mid_min_indexs(i).red   <= k_rgb_lut_2_l(i).max;
						k_lut_update_rgb_max_mid_min_indexs(i).green <= k_rgb_lut_2_l(i).min;
						k_lut_update_rgb_max_mid_min_indexs(i).blue  <= k_rgb_lut_2_l(i).mid;
					end loop;
				else
					for i in 0 to 30 loop
						k_lut_update_rgb_max_mid_min_indexs(i).red   <= k_rgb_lut_2_l(i).max;
						k_lut_update_rgb_max_mid_min_indexs(i).green <= k_rgb_lut_2_l(i).mid;
						k_lut_update_rgb_max_mid_min_indexs(i).blue  <= k_rgb_lut_2_l(i).min;
					end loop;
				end if;
			elsif (incoming_pixels_max_mid_min_rgb_selection.green = rgb_max_pixels) then
				if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
					for i in 0 to 30 loop
						k_lut_update_rgb_max_mid_min_indexs(i).red   <= k_rgb_lut_2_l(i).min;
						k_lut_update_rgb_max_mid_min_indexs(i).green <= k_rgb_lut_2_l(i).max;
						k_lut_update_rgb_max_mid_min_indexs(i).blue  <= k_rgb_lut_2_l(i).mid;
					end loop;
				else
					for i in 0 to 30 loop
						k_lut_update_rgb_max_mid_min_indexs(i).red   <= k_rgb_lut_2_l(i).mid;
						k_lut_update_rgb_max_mid_min_indexs(i).green <= k_rgb_lut_2_l(i).max;
						k_lut_update_rgb_max_mid_min_indexs(i).blue  <= k_rgb_lut_2_l(i).min;
					end loop;
				end if;

			else
				if (incoming_pixels_max_mid_min_rgb_selection.red = rgb_min_pixels) then
					for i in 0 to 30 loop
						k_lut_update_rgb_max_mid_min_indexs(i).red   <= k_rgb_lut_2_l(i).min;
						k_lut_update_rgb_max_mid_min_indexs(i).green <= k_rgb_lut_2_l(i).mid;
						k_lut_update_rgb_max_mid_min_indexs(i).blue  <= k_rgb_lut_2_l(i).max;
					end loop;
				else
					for i in 0 to 30 loop
						k_lut_update_rgb_max_mid_min_indexs(i).red   <= k_rgb_lut_2_l(i).mid;
						k_lut_update_rgb_max_mid_min_indexs(i).green <= k_rgb_lut_2_l(i).min;
						k_lut_update_rgb_max_mid_min_indexs(i).blue  <= k_rgb_lut_2_l(i).max;
					end loop;
				end if;
			end if;
        else
            ------------------------------------------------------------------
            -- Undefined command-index fallback
            -- Prevents stale-profile behavior when software writes an unsupported
            -- selector value by reverting to a known-safe compressed profile.
            ------------------------------------------------------------------
            for i in 0 to 30 loop
                k_lut_update_rgb_max_mid_min_indexs(i) <= remap_max_mid_min_to_rgb(k_rgb_lut_4_l(i), current_rgb_order);
            end loop;
        end if;
    end if;
end process dynamic_lut_remap_proc;
end architecture rtl;
