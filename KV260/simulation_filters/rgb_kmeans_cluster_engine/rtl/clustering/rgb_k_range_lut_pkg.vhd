----------------------------------------------------------------------------------
-- Company      : SA611982
-- Author       : Sakinder Ali
-- Description  : Constant RGB K-range LUT package extracted from rgb_kmeans_cluster_engine
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;

package rgb_k_range_lut_pkg is

    ------------------------------------------------------------------------------
    -- Constant compressed max/mid/min RGB profile tables.
    -- Mutable active/shadow LUT banks remain in the engine or remap module path.
    ------------------------------------------------------------------------------

    constant k_rgb_lut_1_l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,240,230), 
    (240,220,210), 
    (240,220,170), 
    (240,210,150),
    (240,210,180),
    (240,200,140),  
    (240,200,160),  
    (240,180,150),  
    (240,150,140), 
    (180,140,160),  
    (180,160,140),  
    (180,170,120),  
    (180,145,100),  
    (180,140, 90),  
    (180,130, 80),
    (150,140,130),  
    (150,120,110),  
    (150,100, 80),  
    (150, 80, 50),  
    (130,120,100),  
    (130,100, 80),  
    (130, 80, 60),  
    (130, 60, 30),
    (120,110,100),  
    (120,100, 90), 
    (120, 80, 70),  
    (120, 60, 30),
    (100, 90, 70),  
    (100, 70, 40),  
    (100, 50, 10));

    constant k_rgb_lut_22l             : rgb_k_range(0 to 30) := (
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

    constant k_rgb_lut_0_l             : rgb_k_range(0 to 30) := (
    ( 0,  0,  6),
    (255,255,255),
    (250,250,250),
    (240,240,240),
    (230,230,230),
    (220,220,220),
    (210,210,210),
    (200,200,200),
    (190,190,190),
    (180,180,180),
    (170,170,170),
    (160,160,160),
    (150,150,150),
    (140,140,140),
    (130,130,130),
    (120,120,120),
    (110,110,110),
    (100,100,100),
    ( 90, 90, 90),
    ( 80, 80, 80),
    ( 70, 70, 70),
    ( 60, 60, 60),
    ( 50, 50, 50),
    ( 40, 40, 40),
    ( 30, 30, 30),
    ( 20, 20, 20),
    ( 10, 10, 10),
    (  0,  0,  0),
    (255,255,255),
    (150,150,150),
    (100,100,100));

    constant k_rgb_lut_41l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,240,150),
    (240,230,140),
    (220,200,120),
    (255,230, 75),
    (240,220, 75),
    (220,120, 75),
    (200,180,158),
    (180,160,128),
    (160,140,118),
    (140,120, 98),
    (120,100, 88),
    (100, 80, 78),
    (255,210,128),
    (240,190,120),
    (220,170,110),
    (200,150,100),
    (180,130, 80),
    (160,110, 60),
    (140, 90, 40),
    (120, 70, 20),
    (100, 50,  0),
    (255,150, 75),
    (240,100, 75),
    (220, 80, 75),
    (200,140,100),
    (180,120, 80),
    (160,100, 60),
    (140, 80, 40),
    (120, 60, 20),
    (100, 40,  0));

    constant k_rgb_lut_42l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,251,242),
    (255,241,232),
    (255,231,202),
    (255,221,182),
    (255,211,122),
    (255,201,142),
    (255,191,132),
    (255,181,122),
    (255,171,112),
    (230,191,172),
    (230,181,162),
    (230, 81, 62),
    (220,181,142),
    (220,171,132),
    (200, 51, 12),
    (200,181, 92),
    (180,161,132),
    (180,151,122),
    (170,151,112),
    (170,141,102),
    (150, 31, 22),
    (150, 71, 42),
    (130, 91, 62),
    (130, 81, 52),
    (120, 81, 42),
    (120, 71, 32),
    (100, 51, 22),
    (100, 51, 22),
    (100, 51, 22),
    ( 40, 21, 12));

    constant k_rgb_lut_43l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (240,220, 75),
    (240,220, 75),
    (240,220, 75),
    (200,180,158),
    (180,160,128),
    (180,160,128),
    (180,160,128),
    (120,100, 88),
    (120,100, 88),
    (240,190,120),
    (240,190,120),
    (240,190,120),
    (200,150,100),
    (200,150,100),
    (160,110, 60),
    (160,110, 60),
    (120, 70, 20),
    (120, 70, 20),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (207,150, 95),
    (161,110, 75),
    (127, 68, 34),
    (140, 80, 40),
    (120, 60, 20),
    (100, 40,  0));

    constant k_rgb_lut_44l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (180,160,128),
    (180,160,128),
    (180,160,128),
    (180,160,128),
    (180,160,128),
    (120,100, 88),
    (120,100, 88),
    (120,100, 88),
    (120,100, 88),
    (200,150,100),
    (200,150,100),
    (200,150,100),
    (200,150,100),
    (120, 70, 20),
    (120, 70, 20),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (207,150, 95),
    (161,110, 75),
    (127, 68, 34),
    (140, 80, 40),
    (120, 60, 20),
    (100, 40,  0));

    constant k_rgb_lut_45l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,240,150),
    (220,200,120),
    (220,200,120),
    (220,200,120),
    (220,200,120),
    (220,120, 75),
    (160,140,118),
    (160,140,118),
    (160,140,118),
    (100, 80, 78),
    (100, 80, 78),
    (100, 80, 78),
    (255,240,230),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (207,150, 95),
    (161,110, 75),
    (127, 68, 34),
    (120, 70, 20),
    (100, 50,  0),
    (255,150, 75),
    (240,100, 75),
    (220, 80, 75),
    (200,140,100),
    (180,120, 80),
    (160,100, 60),
    (140, 80, 40),
    (120, 60, 20),
    (100, 40,  0));

    constant k_rgb_lut_46l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,240,  0),
    (240,230,  0),
    (220,200,  0),
    (255,230,  0),
    (255,240,  0),
    (246,216,  0),
    (236,192,  0),
    (220,120,  0),
    (207,150,  0),
    (165,100,  0),
    (127, 68,  0),
    (209,168,  0),
    (200,180,  0),
    (180,160,  0),
    (160,140,  0),
    (140,120,  0),
    (120,100,  0),
    (100, 80,  0),
    (240,190,  0),
    (200,150,  0),
    (180,130,  0),
    (160,110,  0),
    (140, 90,  0),
    (240,100,  0),
    (220, 80,  0),
    (180,120,  0),
    (160,100,  0),
    (140, 80,  0),
    (120, 60,  0),
    (100, 40,  0));

    constant k_rgb_lut_47l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,251,242),
    (255,241,232),
    (255,231,202),
    (255,221,182),
    (209,168,138),
    (255,201,142),
    (255,191,132),
    (255,181,122),
    (255,240,230),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (220,120, 75),
    (207,150, 95),
    (200,150,100),
    (127, 68, 34),
    (209,168,138),
    (180,151,122),
    (170,151,112),
    (170,141,102),
    (200,150,100),
    (150, 71, 42),
    (130, 91, 62),
    (130, 81, 52),
    (120, 81, 42),
    (120, 71, 32),
    (100, 51, 22),
    (100, 51, 22),
    (100, 51, 22),
    ( 40, 21, 12));

    constant k_rgb_lut_48l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,230,140),
    (240,220, 75),
    (240,220, 75),
    (255,240,230),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (220,120, 75),
    (207,150, 95),
    (165,100, 80),
    (127, 68, 34),
    (209,168,138),
    (240,190,120),
    (240,190,120),
    (240,190,120),
    (200,150,100),
    (200,150,100),
    (160,110, 60),
    (160,110, 60),
    (120, 70, 20),
    (120, 70, 20),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (207,150, 95),
    (161,110, 75),
    (127, 68, 34),
    (140, 80, 40),
    (120, 60, 20),
    (100, 40,  0));

    constant k_rgb_lut_49l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (240,230,140),
    (180,160,128),
    (180,160,128),
    (180,160,128),
    (180,160,128),
    (180,160,128),
    (120,100, 88),
    (120,100, 88),
    (120,100, 88),
    (120,100, 88),
    (200,150,100),
    (200,150,100),
    (200,150,100),
    (200,150,100),
    (120, 70, 20),
    (120, 70, 20),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (207,150, 95),
    (161,110, 75),
    (127, 68, 34),
    (140, 80, 40),
    (120, 60, 20),
    (100, 40,  0));

    constant k_rgb_lut_50l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,240,150),
    (220,200,120),
    (220,200,120),
    (220,200,120),
    (209,168,138),
    (220,120, 75),
    (165,100, 80),
    (165,100, 80),
    (165,100, 80),
    (100, 80, 78),
    (100, 80, 78),
    (100, 80, 78),
    (255,240,230),
    (255,240,230),
    (246,216,192),
    (236,192,145),
    (207,150, 95),
    (161,110, 75),
    (127, 68, 34),
    (120, 70, 20),
    (100, 50,  0),
    (255,150, 75),
    (240,100, 75),
    (220, 80, 75),
    (200,140,100),
    (180,120, 80),
    (160,100, 60),
    (140, 80, 40),
    (120, 60, 20),
    (100, 40,  0));

    constant k_rgb_lut_51l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (150,140,130),
    (148,137,120),
    (146,134,110),
    (144,131,100),
    (142,128, 90),
    (140,125, 80),
    (138,122, 70),
    (136,119, 60),
    (134,116, 50),
    (132,113, 40),
    (130,110, 30),
    (128,107, 20),
    (126,104, 10),
    (124,101, 0),
    (122, 98, 10),
    (120, 95, 20),
    (118, 92, 30),
    (116, 89, 40),
    (114, 86, 50),
    (112, 83, 60),
    (110, 80, 70),
    (108, 77, 10),
    (106, 74, 20),
    (104, 71, 30),
    (102, 68, 40),
    (100, 65, 50),
    (100, 62, 20),
    (100, 59, 30),
    (100, 56, 40),
    (100, 53, 0));

    constant k_rgb_lut_52l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,150),
    (200,160,120),
    (170,110, 60),
    (144,131,100),
    (142,128, 90),
    (140,125, 80),
    (138,122, 70),
    (136,119, 60),
    (134,116, 50),
    (132,113, 40),
    (130,110, 30),
    (128,107, 20),
    (126,104, 10),
    (124,101, 0),
    (122, 98, 10),
    (120, 95, 20),
    (118, 92, 30),
    (116, 89, 40),
    (114, 86, 50),
    (112, 83, 60),
    (110, 80, 70),
    (108, 77, 10),
    (106, 74, 20),
    (104, 71, 30),
    (102, 68, 40),
    (100, 65, 50),
    (100, 62, 20),
    (100, 59, 30),
    (100, 56, 40),
    (100, 53, 0));

    constant k_rgb_lut_53l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,150),
    (200,160,120),
    (170,110, 60),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (110, 80, 70),
    (108, 77, 10),
    (106, 74, 20),
    (104, 71, 30),
    (102, 68, 40),
    (100, 65, 50),
    (100, 62, 20),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40));

    constant k_rgb_lut_54l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,150),
    (200,160,120),
    (170,110, 60),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40));

    constant k_rgb_lut_55l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,200,150),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (144,131,100),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (128,107, 20),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (112, 83, 60),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40),
    (100, 56, 40));

    constant k_rgb_lut_56l             : rgb_k_range(0 to 30) := (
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
    (200,200,  0),
    (160,160,  0),
    (140,140,  0),
    (120,120,  0),
    (100,100,  0),
    (160,120, 70),
    (160,110, 50),
    (160,100, 40),
    (160, 90, 30),
    (160, 80, 20),
    (160, 70, 10),
    (140,100, 40),
    (140,100, 30),
    (140,100, 20),
    (140,100, 10),
    (120, 80,  0),
    (120, 70,  0),
    (100, 90,  0),
    (100, 80,  0),
    (100, 70,  0));

    constant k_rgb_lut_57l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,240,  0),
    (240,200,  0),
    (240,180,  0),
    (230,230,  0),
    (230,160,  0),
    (230,180,  0),
    (200,160,  0),
    (200,150,  0),
    (200,140,  0),
    (200,130,  0),
    (200,200,  0),
    (160,160,  0),
    (140,140,  0),
    (120,120,  0),
    (100,100,  0),
    (160,120,  0),
    (160,110,  0),
    (160,100,  0),
    (160, 90,  0),
    (160, 80,  0),
    (160, 70,  0),
    (140,100,  0),
    (140,100,  0),
    (140,100,  0),
    (140,100,  0),
    (120, 80,  0),
    (120, 70,  0),
    (100, 90,  0),
    (100, 80,  0),
    (100, 70,  0));

    constant k_rgb_lut_58l             : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (240,240,  0),
    (240,200,  0),
    (240,180,  0),
    (230,230,  0),
    (230,160,  0),
    (230,180,  0),
    (255,240,230),-- compressed warm/brown profile boundary value
    (246,216,192),-- compressed warm/brown profile boundary value
    (236,192,145),-- compressed warm/brown profile boundary value
    (220,120, 75),-- compressed warm/brown profile boundary value
    (207,150, 95),-- compressed warm/brown profile boundary value
    (165,100, 80),-- compressed warm/brown profile boundary value
    (127, 68, 34),-- compressed warm/brown profile boundary value
    (209,168,138),-- compressed warm/brown profile boundary value
    (200,150,100),-- compressed warm/brown profile boundary value
    (200,100,100),
    (200,200,  0),
    (160,160,  0),
    (120,120,  0),
    (100,100,  0),
    (160,120,  0),
    (160,110,  0),
    (160,100,  0),
    (160, 90,  0),
    (160, 80,  0),
    (140,100,  0),
    (100, 50, 50),
    (120, 80,  0),
    (100, 90,  0),
    (100, 80,  0));

    constant k_rgb_lut_59l             : rgb_k_range(0 to 30) := (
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


    ------------------------------------------------------------------------------
    -- Application-specific 31-entry centroid LUT libraries.
    -- Values are taken from "Application-Specific LUT Library Examples.docx".
    -- Tuple order follows the source tables as R, G, B while using the existing
    -- rgb_k_range/k_range storage record slots.
    ------------------------------------------------------------------------------

    -- Agriculture & Precision Farming
    constant agriculture_precision_farming          : rgb_k_range(0 to 30) := (
    ( 34, 85, 26),--Healthy canopy - dense chlorophyll-rich dark green
    ( 52,110, 38),--Healthy canopy - mid-density bright green
    ( 76,130, 52),--Healthy canopy - light green (young growth / thin canopy)
    ( 98,140, 40),--Nitrogen-stressed foliage - yellow-green, pale
    (148,158, 42),--Nitrogen-stressed - chlorotic, desaturated lime
    (168,152, 48),--Drought-stressed canopy - warm pale yellow
    (175,138, 62),--Drought-stressed - dry leaf, yellow-brown tint
    (140,108, 55),--Severely drought-stressed - tan-brown senescent
    (118, 90, 44),--Diseased leaf - mottled yellow-brown, necrosis onset
    ( 96, 70, 30),--Diseased / dead leaf tissue - dark brown necrotic
    ( 88,148, 56),--Weed - bright saturated green, broad-leaf species
    (102,162, 74),--Weed - lighter lime-green, grass-type species
    (138,100, 62),--Bare soil - red-brown loam (iron-rich)
    (155,118, 72),--Bare soil - light clay, sandy loam
    (100, 78, 50),--Bare soil - dark moist loam
    ( 82, 60, 40),--Bare soil - dark wet peat / peaty clay
    (185,158,110),--Dry stubble / straw residue - pale golden
    ( 28, 58,112),--Open water / irrigation channel - deep blue
    ( 52,110,118),--Shallow water / wet field surface - teal-blue
    (200,210,215),--Plastic mulch - white / bright reflective
    ( 24, 22, 20),--Plastic mulch - black ground cover film
    (165,168,172),--Plastic mulch / greenhouse cover - silver-grey
    ( 40, 42, 55),--Shadow on vegetation - dark blue-green tint
    ( 50, 55, 65),--Shadow on soil - cool dark grey
    (108,162,215),--Clear sky - mid blue
    (155,195,230),--Hazy sky / light overcast - pale blue-white
    (175,175,175),--Gravel path / road surface - neutral grey
    (148,135,105),--Gravel with soil mix - warm grey-brown
    (220,200,145),--Dry crop residue / chaff - pale amber
    ( 58, 95, 60),--Cover crop / legume inter-row - medium olive green
    (245,245,242) --Calibration target / bright reference - near-white
    );

    -- Autonomous Vehicles & ADAS
    constant autonomous_vehicles_adas               : rgb_k_range(0 to 30) := (
    ( 72, 72, 72),--Dry asphalt road - dark neutral grey
    ( 95, 96, 98),--Dry asphalt road - mid grey with blue tint
    (118,118,118),--Concrete road / light pavement - medium grey
    ( 55, 58, 65),--Wet asphalt - dark, reflective blue-grey
    ( 38, 40, 48),--Wet road at night - near-black with specular
    (235,235,235),--White lane marking - solid or dashed line
    (215,185, 40),--Yellow lane marking - centre line / edge line
    (185,185,185),--Faded lane marking - worn white
    (205, 50, 40),--Traffic sign background - red (stop, prohibition)
    ( 42,148, 52),--Traffic signal - green phase
    (230,180, 25),--Traffic signal / warning sign - amber/yellow
    ( 30, 80,175),--Information sign background - blue
    (240,240,240),--Traffic sign - white background (regulatory)
    (175,145,118),--Pedestrian - average skin tone, exposed skin areas
    ( 55, 55, 55),--Pedestrian clothing - dark (black / navy jacket)
    (200,200,198),--Pedestrian clothing - light (white / pale grey)
    ( 38, 88, 35),--Roadside vegetation - green shrubs / grass
    ( 25, 55, 20),--Dense roadside tree canopy - dark green
    (100,145,200),--Clear daytime sky - medium blue
    (165,195,225),--Overcast sky / hazy - pale grey-blue
    (148,150,155),--Vehicle body - metallic silver / light grey
    ( 30, 30, 30),--Vehicle body - black / very dark
    (215,215,215),--Vehicle body - white
    (185, 38, 35),--Vehicle body - red
    (225,180, 60),--Vehicle headlamp / street lamp - warm white-yellow
    (155,135,105),--Building facade - brick / stone beige
    (128,128,128),--Building facade - concrete grey
    ( 22, 22, 28),--Shadow region - deep shadow on road or sidewalk
    ( 45, 45, 52),--Night ambient - poorly lit road region
    (195,130, 55),--Construction zone - orange barrier / cone
    ( 88, 70, 52) --Unpaved / dirt road shoulder - warm dark tan
    );

    -- Industrial Visual Inspection
    constant industrial_visual_inspection           : rgb_k_range(0 to 30) := (
    (195,195,198),--Raw machined metal - polished silver-grey
    (165,165,168),--Brushed aluminium - mid silver, directional texture
    (128,128,132),--Matte metal surface - dull grey, no specular
    (240,240,245),--Specular highlight on metal - near-white glare
    (178, 98, 42),--Oxidized metal / rust - orange-brown
    (148, 72, 28),--Heavy rust - dark red-brown corrosion
    (115, 60, 22),--Severe corrosion - deep burnt orange-brown
    ( 42, 88, 52),--PCB substrate - FR4 green laminate
    ( 28, 65, 35),--PCB substrate - dark green (conformal coat applied)
    (210,208,195),--Solder joint - bright fresh SnAgCu solder, silver
    (170,165,148),--Solder joint - aged / dull solder, acceptable
    (135,128,110),--Cold solder joint - dark dull grey, defect indicator
    ( 18, 18, 18),--Black plastic housing / casing part
    (232,232,230),--White plastic / nylon part
    ( 88, 88, 90),--Dark grey plastic - ABS moulded component
    (215,100, 35),--Painted surface - industrial orange (hazard colour)
    ( 30, 65,140),--Painted surface - machinery blue (standard RAL)
    (235,220, 80),--Adhesive / epoxy bleed - yellow-amber, cured
    (210,205,160),--Adhesive - partially cured, pale yellow
    ( 22, 22, 22),--Conveyor belt surface - black rubber
    ( 55, 50, 48),--Conveyor belt - worn/dirty black, dark grey-brown
    (190,175,148),--Anodized aluminium - champagne/gold anodize
    ( 60, 80, 95),--Anodized aluminium - dark blue anodize
    (148, 38, 30),--Paint defect / discoloration - red anomaly on grey part
    (200,195,188),--Ceramic / white alumina component
    (245,242,238),--Background reference - white inspection table/backlight
    (105, 88, 62),--Contamination - oil stain, dark warm brown on metal
    ( 75, 72, 68),--Scratch mark on dark surface - micro-bright grey streak
    (218,215,208),--Zinc die-cast surface - pale silver-white
    ( 95, 58, 20),--Thermal discoloration / heat tint on steel - golden brown
    (155,148,142) --Stamped sheet metal - medium grey, formed surface
    );

    -- Medical Imaging (Endoscopy / Histology)
    constant medical_imaging_endoscopy_histology    : rgb_k_range(0 to 30) := (
    (225,158,145),--Healthy gastric mucosa - pale pink-salmon
    (210,138,125),--Healthy colonic mucosa - salmon-pink
    (195,115,105),--Mildly inflamed mucosa - deeper pink
    (178, 58, 58),--Acutely inflamed / hyperaemic tissue - vivid red
    (148, 35, 35),--Severely inflamed / ulcerated tissue - deep red
    (185, 80, 75),--Polyp surface - irregular medium red-pink
    (160, 62, 60),--Adenomatous polyp - dark red-pink lobulated
    ( 95, 25, 20),--Active bleeding - bright arterial red
    ( 55, 10, 10),--Dark / pooled blood - near-black red
    (122, 72, 45),--Necrotic tissue - dark yellow-brown
    ( 68, 45, 35),--Deep necrosis - dark brown-grey
    (178,168, 48),--Bile - yellow-green fluid
    (205,198, 85),--Bile - pale yellow, dilute
    (195,188,195),--Surgical instrument - silver-blue metal shaft
    (172,178,188),--Endoscope tip / biopsy forceps - pale steel blue
    (235,235,245),--Suture material - white with blue tint
    (245,245,242),--Lens flare / illumination highlight - near-white
    (255,250,248),--Over-exposed region / specular reflection - white
    ( 82, 48,118),--H&E stain - hematoxylin, cell nucleus, deep purple
    (115, 58,148),--H&E stain - hematoxylin, dense nuclear chromatin, violet
    (215,125,148),--H&E stain - eosin, cytoplasm, bright pink
    (238,165,175),--H&E stain - eosin, pale cytoplasm / extracellular matrix
    (190,205,225),--Collagen fibers - pale blue (Masson trichrome)
    (235,225,210),--Adipose / fat tissue - near-white clear vacuoles
    (210,185,175),--Fibrous stroma - pale pink-beige connective tissue
    (155, 98, 88),--Granulation tissue - vascular pink, irregular
    ( 38, 90, 48),--Intestinal mucosa fold - deep green shadow (NBI mode)
    ( 12, 12, 12),--Background / dark endoscope lumen - near-black
    (145,140,135),--Mucus layer - translucent grey over tissue
    (175,145,120),--Submucosal tissue - exposed, warm beige-pink
    (108, 82, 65) --Scarring / fibrosis visible through mucosa - dusky brown
    );

    -- Cinematic Color Grading
    constant cinematic_color_grading                : rgb_k_range(0 to 30) := (
    (238,168, 62),--Golden hour - warm amber sunlight
    (220,138, 48),--Golden hour - deep amber, low sun haze
    (248,205,128),--Golden hour - pale gold diffusion glow
    (195,128, 80),--Golden hour - warm skin tone in sunlight
    (168,108, 68),--Golden hour - shadow in warm light, medium skin
    ( 22, 42, 98),--Cool night - deep navy blue ambient
    ( 38, 68,135),--Cool night - mid blue sky / exterior night
    ( 48,118,138),--Cool night - teal neon / wet pavement reflection
    ( 18, 28, 48),--Cool night - deep shadow, near-black blue
    ( 72,145,158),--Cool night - cyan-teal fill light
    ( 42, 42, 42),--Noir - deep shadow, near-black neutral
    ( 72, 72, 72),--Noir - dark grey midtone
    (115,115,112),--Noir - warm neutral grey
    (165,162,158),--Noir - desaturated light grey
    (220,218,215),--Noir - near-white, overexposed highlights
    ( 28,195,218),--Tropical - cyan aqua sea / pool water
    (215, 48,145),--Tropical - vivid magenta-pink flower / neon sign
    ( 88,195, 62),--Tropical - vibrant lime green vegetation
    (245,118, 62),--Tropical - coral / bright orange fruit / sunset
    (255,225, 28),--Tropical - vivid yellow highlight / sunshine
    ( 12,245,238),--Futuristic / cyberpunk - neon cyan glow
    ( 18,115,245),--Futuristic - electric neon blue
    (118, 22,188),--Futuristic - deep neon purple / ultraviolet
    (  8,  8, 15),--Futuristic - near-black void / deep space
    (245, 28, 62),--Futuristic - hot red accent / danger indicator
    (155,118, 88),--Period drama - warm sepia skin tone
    (188,155,108),--Period drama - warm parchment / candlelight highlight
    ( 95, 72, 48),--Period drama - aged brown shadow, warm low-key
    (212,195,172),--Romantic - soft warm blush highlight
    (180,155,165),--Romantic - desaturated lilac midtone
    (245,240,235) --Overexposed highlight / lens bloom - warm near-white
    );

constant rgb_k_range_industrial : rgb_k_range(0 to 30) := (
    ( 32, 30, 28),
    ( 48, 34, 16),
    ( 64, 42, 18),
    ( 80, 50, 20),
    ( 96, 58, 22),
    (112, 66, 24),
    (128, 74, 26),
    (144, 82, 28),
    (160, 90, 30),
    (176, 98, 32),
    (192,106, 34),
    (208,114, 36),
    (224,122, 38),
    (240,130, 40),
    ( 76, 72, 24),
    (104,100, 28),
    (132,128, 32),
    (160,154, 36),
    (188,180, 40),
    (216,206, 44),
    ( 92, 60, 60),
    (120, 80, 80),
    (148,100,100),
    (176,120,120),
    (204,140,140),
    ( 96, 96, 96),
    (128,128,128),
    (160,160,160),
    (192,192,192),
    (224,224,224),
    (245,245,245)
);

constant rgb_k_range_veg : rgb_k_range(0 to 30) := (
    ( 30, 22, 12),
    ( 40, 28, 16),
    ( 52, 36, 20),
    ( 64, 44, 24),
    ( 78, 54, 28),
    ( 92, 64, 32),
    (108, 76, 36),
    (124, 90, 40),
    (140,104, 44),
    (156,118, 48),
    (170,132, 52),
    (184,146, 56),
    (198,160, 60),
    (210,174, 68),
    (220,188, 80),
    (228,200, 92),
    (234,208,104),
    (240,216,116),
    (244,222,128),
    (248,228,140),
    (250,234,154),
    (244,230,170),
    (238,224,186),
    (232,218,196),
    (226,210,162),
    (220,202,168),
    (214,194,174),
    (208,186,180),
    (202,186,170),
    (196,180,166),
    (245,245,240)
);
constant rgb_k_range_skin : rgb_k_range(0 to 30) := (
    ( 36, 24, 16),
    ( 44, 30, 20),
    ( 52, 36, 24),
    ( 60, 42, 28),
    ( 70, 48, 32),
    ( 80, 56, 36),
    ( 92, 64, 40),
    (104, 72, 46),
    (116, 82, 52),
    (128, 92, 58),
    (140,102, 64),
    (152,112, 70),
    (164,122, 76),
    (176,132, 84),
    (186,142, 92),
    (196,152,100),
    (206,162,108),
    (216,172,116),
    (224,182,126),
    (230,192,138),
    (236,202,150),
    (240,212,164),
    (244,220,178),
    (246,228,192),
    (248,234,206),
    (250,238,218),
    (244,236,228),
    (236,228,220),
    (228,220,212),
    (216,208,198),
    (245,245,242)
);

constant k_lut_max_mid_min_Spread_160_Max_255_to_170 : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,175, 95),
    (252,172, 92),
    (249,169, 89),
    (246,166, 86),
    (243,163, 83),
    (240,160, 80),
    (237,157, 77),
    (234,154, 74),
    (232,152, 72),
    (229,149, 69),
    (226,146, 66),
    (223,143, 63),
    (220,140, 60),
    (217,137, 57),
    (214,134, 54),
    (211,131, 51),
    (208,128, 48),
    (205,125, 45),
    (202,122, 42),
    (199,119, 39),
    (196,116, 36),
    (193,113, 33),
    (190,110, 30),
    (187,107, 27),
    (185,105, 25),
    (182,102, 22),
    (179, 99, 19),
    (176, 96, 16),
    (173, 93, 13),
    (170, 90, 10)
);
constant k_lut_max_mid_min_Spread_10_Max_255_to_170 : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (255,250,245),
    (252,247,242),
    (249,244,239),
    (246,241,236),
    (243,238,233),
    (240,235,230),
    (237,232,227),
    (234,229,224),
    (232,227,222),
    (229,224,219),
    (226,221,216),
    (223,218,213),
    (220,215,210),
    (217,212,207),
    (214,209,204),
    (211,206,201),
    (208,203,198),
    (205,200,195),
    (202,197,192),
    (199,194,189),
    (196,191,186),
    (193,188,183),
    (190,185,180),
    (187,182,177),
    (185,180,175),
    (182,177,172),
    (179,174,169),
    (176,171,166),
    (173,168,163),
    (170,165,160)
);
constant k_lut_max_mid_min_Spread_10_Max_170_to_85 : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (170,165,160),
    (167,162,157),
    (164,159,154),
    (161,156,151),
    (158,153,148),
    (155,150,145),
    (152,147,142),
    (149,144,139),
    (147,142,137),
    (144,139,134),
    (141,136,131),
    (138,133,128),
    (135,130,125),
    (132,127,122),
    (129,124,119),
    (126,121,116),
    (123,118,113),
    (120,115,110),
    (117,112,107),
    (114,109,104),
    (111,106,101),
    (108,103, 98),
    (105,100, 95),
    (102, 97, 92),
    (100, 95, 90),
    ( 97, 92, 87),
    ( 94, 89, 84),
    ( 91, 86, 81),
    ( 88, 83, 78),
    ( 85, 80, 75)
);
constant k_lut_max_mid_min_Spread_20_Max_85_to_5 : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    ( 85, 75, 65),
    ( 82, 72, 62),
    ( 79, 69, 59),
    ( 77, 67, 57),
    ( 74, 64, 54),
    ( 71, 61, 51),
    ( 68, 58, 48),
    ( 66, 56, 46),
    ( 63, 53, 43),
    ( 60, 50, 40),
    ( 57, 47, 37),
    ( 55, 45, 35),
    ( 52, 42, 32),
    ( 49, 39, 29),
    ( 46, 36, 26),
    ( 44, 34, 24),
    ( 41, 31, 21),
    ( 38, 28, 18),
    ( 35, 25, 15),
    ( 33, 23, 13),
    ( 30, 20, 10),
    ( 27, 17,  7),
    ( 24, 14,  4),
    ( 22, 12,  2),
    ( 19,  9,  0),
    ( 16,  6,  0),
    ( 13,  3,  0),
    ( 10,  0,  0),
    (  8,  0,  0),
    (  5,  0,  0)
);
constant k_lut_max_mid_min_Profile18_Neon_Sunset_Cyan_Magenta : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (250, 97,  8),
    (243,120,117),
    (228,164,  4),
    (228, 62, 36),
    (221,118, 48),
    (209,122,109),
    (203, 19,  7),
    (202,198,123),
    (200,145, 76),
    (196,136,110),
    (190,119,  4),
    (190, 78, 76),
    (180,133, 78),
    (167,121, 75),
    (166,137, 62),
    (162, 53, 53),
    (155,111,102),
    (152,103, 23),
    (144, 76, 57),
    (144,143,111),
    (139, 84, 17),
    (133,108, 70),
    (119, 64, 43),
    (104, 65,  9),
    ( 84, 78, 47),
    ( 76, 46, 12),
    ( 72, 40, 24),
    ( 65, 44, 38),
    ( 64, 44,  2),
    ( 41, 28,  5)
);
constant k_lut_max_mid_min_Profile18_Portrait_Cartoon_Output : rgb_k_range(0 to 30) := (
    (  0,  0,  0),
    (249,245,232),
    (246,218,180),
    (245,237,222),
    (244,240, 95),
    (236,203,164),
    (232,170,128),
    (225,191,152),
    (222, 77, 59),
    (220,152,108),
    (211,179,141),
    (196,136, 98),
    (188,159,123),
    (173,157,142),
    (169,124, 93),
    (165, 46, 34),
    (164, 98, 65),
    (163,134,100),
    (140,110, 76),
    (135, 78, 53),
    (114, 75, 57),
    (113, 86, 58),
    ( 99, 61, 45),
    ( 85, 60, 35),
    ( 85, 48, 35),
    ( 69, 39, 29),
    ( 53, 52, 46),
    ( 53, 28, 19),
    ( 39, 19, 12),
    ( 31, 29, 28),
    ( 14,  7,  5)
);
constant k_lut_max_mid_min_Profile18_Extra_Flat_Cartoon : rgb_k_range(0 to 30) := (
    (  0,  0,  0),

    (245,238,220),
    (245,238,220),
    (245,238,220),
    (245,238,220),
    (245,238,220),
    (245,238,220),

    (210,145, 95),
    (210,145, 95),
    (210,145, 95),
    (210,145, 95),
    (210,145, 95),
    (210,145, 95),

    (135, 82, 55),
    (135, 82, 55),
    (135, 82, 55),
    (135, 82, 55),
    (135, 82, 55),
    (135, 82, 55),

    ( 62, 38, 28),
    ( 62, 38, 28),
    ( 62, 38, 28),
    ( 62, 38, 28),
    ( 62, 38, 28),
    ( 62, 38, 28),

    ( 14,  8,  6),
    ( 14,  8,  6),
    ( 14,  8,  6),
    ( 14,  8,  6),
    ( 14,  8,  6),
    ( 14,  8,  6)
);
constant k_lut_max_mid_min_Profile18_Flat_Cartoon : rgb_k_range(0 to 30) := (
    (  0,  0,  0),

    (248,242,230),
    (248,242,230),
    (248,242,230),

    (232,192,150),
    (232,192,150),
    (232,192,150),

    (205,145, 95),
    (205,145, 95),
    (205,145, 95),
    (205,145, 95),

    (165,105, 70),
    (165,105, 70),
    (165,105, 70),
    (165,105, 70),

    (120, 75, 50),
    (120, 75, 50),
    (120, 75, 50),
    (120, 75, 50),

    ( 75, 45, 32),
    ( 75, 45, 32),
    ( 75, 45, 32),
    ( 75, 45, 32),

    ( 36, 24, 20),
    ( 36, 24, 20),
    ( 36, 24, 20),
    ( 36, 24, 20),

    ( 14,  8,  6),
    ( 14,  8,  6),
    ( 14,  8,  6),
    ( 14,  8,  6)
);
end package rgb_k_range_lut_pkg;
