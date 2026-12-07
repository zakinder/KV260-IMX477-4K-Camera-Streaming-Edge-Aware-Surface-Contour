-- PIC99 portrait grade. The palette and integer thresholds were fitted offline
-- on the paired camera photograph and the supplied matte illustration.
-- Runtime inputs are local RGB, contrast and texture. No raster addresses.
library ieee;
use ieee.std_logic_1164.all;
use work.rgb_live_matte_pkg.all;

package surface_matte_grade is
    subtype matte_index is positive range 1 to 24;
    type matte_palette_t is array (matte_index) of rgb8;
    constant MATTE_PALETTE : matte_palette_t := (
         1 => (214, 212, 209),
         2 => (194, 192, 192),
         3 => (228, 172, 139),
         4 => (170, 168, 170),
         5 => (186, 164, 147),
         6 => (211, 156, 119),
         7 => (156, 153, 152),
         8 => (198, 145, 112),
         9 => (168, 143, 125),
        10 => (138, 137, 139),
        11 => (192, 125, 107),
        12 => (177, 127,  98),
        13 => (135, 123, 113),
        14 => (164, 119,  90),
        15 => (150, 110,  85),
        16 => (117, 107, 100),
        17 => (136, 100,  76),
        18 => ( 94,  90,  88),
        19 => (117,  86,  64),
        20 => ( 88,  73,  61),
        21 => ( 60,  60,  61),
        22 => ( 66,  54,  45),
        23 => ( 47,  45,  44),
        24 => ( 36,  35,  35));
    -- Q4 first-order mean, gain 1/16. Seed on the top and left borders.
    subtype mean_q4 is natural range 0 to 4080;
    function update_mean(sample : byte_value; previous : mean_q4; border : boolean) return mean_q4;
    function matte_slot(fine, broad, surround, wide, local : rgb8; light, texture : byte_value;
                        eye_code : natural) return matte_index;
end package;

package body surface_matte_grade is
    type attributes is record
        fine_y : byte_value;
        fine_rg, fine_gb, fine_rb : integer range -255 to 255;
        fine_hue : integer range -510 to 510;
        broad_y : byte_value;
        broad_rg, broad_gb, broad_rb : integer range -255 to 255;
        broad_hue : integer range -510 to 510;
        context_y : byte_value;
        context_rg, context_gb, context_rb : integer range -255 to 255;
        context_hue : integer range -510 to 510;
        wide_y : byte_value;
        wide_rg, wide_gb, wide_rb : integer range -255 to 255;
        wide_hue : integer range -510 to 510;
        local_y : byte_value;
        local_rg, local_gb, local_rb : integer range -255 to 255;
        local_hue : integer range -510 to 510;
        detail, scale_delta : integer range -255 to 255;
        texture : byte_value;
    end record;

    function update_mean(sample : byte_value; previous : mean_q4; border : boolean) return mean_q4 is
    begin
        if border then return 16 * sample; end if;
        return (15 * previous + 16 * sample + 8) / 16;
    end;

    -- The root partitions by color and brightness. Each subtree returns a
    -- palette index directly; even transition pixels stay on the fixed palette.
    function region_lll(p : attributes) return matte_index is
    begin
        if p.local_rb <= 4 then
            if p.scale_delta <= 0 then
                if p.wide_rg <= 7 then
                    if p.local_y <= 32 then
                        if p.context_y <= 25 then
                            return 21;
                        else
                            if p.detail <= 2 then
                                if p.scale_delta <= -1 then
                                    if p.wide_rb <= -1 then
                                        if p.fine_y <= 27 then
                                            return 24;
                                        else
                                            return 21;
                                        end if;
                                    else
                                        return 24;
                                    end if;
                                else
                                    return 24;
                                end if;
                            else
                                if p.local_hue <= -2 then
                                    return 21;
                                else
                                    return 24;
                                end if;
                            end if;
                        end if;
                    else
                        if p.context_y <= 28 then
                            return 21;
                        else
                            if p.fine_y <= 39 then
                                return 24;
                            else
                                if p.context_y <= 51 then
                                    return 18;
                                else
                                    return 24;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.scale_delta <= -3 then
                        if p.local_rb <= 2 then
                            if p.fine_y <= 32 then
                                return 24;
                            else
                                if p.scale_delta <= -8 then
                                    return 24;
                                else
                                    return 23;
                                end if;
                            end if;
                        else
                            if p.fine_y <= 41 then
                                if p.scale_delta <= -4 then
                                    return 24;
                                else
                                    return 23;
                                end if;
                            else
                                if p.wide_rb <= 18 then
                                    return 18;
                                else
                                    return 23;
                                end if;
                            end if;
                        end if;
                    else
                        if p.fine_rb <= 1 then
                            return 24;
                        else
                            if p.broad_rb <= 8 then
                                return 22;
                            else
                                return 20;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.local_y <= 31 then
                    if p.context_y <= 25 then
                        return 21;
                    else
                        if p.wide_hue <= -4 then
                            return 24;
                        else
                            if p.detail <= -2 then
                                return 24;
                            else
                                if p.wide_rg <= 1 then
                                    return 21;
                                else
                                    return 24;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.wide_rg <= 0 then
                        if p.local_rg <= 0 then
                            return 21;
                        else
                            return 18;
                        end if;
                    else
                        if p.wide_y <= 31 then
                            return 24;
                        else
                            return 21;
                        end if;
                    end if;
                end if;
            end if;
        else
            if p.local_y <= 32 then
                if p.wide_hue <= 3 then
                    if p.wide_y <= 31 then
                        if p.fine_y <= 25 then
                            return 24;
                        else
                            return 19;
                        end if;
                    else
                        if p.fine_y <= 37 then
                            if p.context_y <= 28 then
                                return 21;
                            else
                                if p.wide_rg <= 5 then
                                    return 24;
                                else
                                    if p.scale_delta <= -2 then
                                        return 23;
                                    else
                                        if p.broad_rg <= 4 then
                                            return 22;
                                        else
                                            return 24;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.fine_y <= 40 then
                                return 23;
                            else
                                if p.wide_y <= 72 then
                                    return 20;
                                else
                                    return 24;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.wide_rb <= 26 then
                        if p.fine_y <= 30 then
                            if p.fine_y <= 26 then
                                return 24;
                            else
                                return 22;
                            end if;
                        else
                            if p.wide_rb <= 15 then
                                if p.scale_delta <= -3 then
                                    return 23;
                                else
                                    return 21;
                                end if;
                            else
                                if p.fine_y <= 32 then
                                    return 22;
                                else
                                    if p.wide_y <= 51 then
                                        if p.detail <= -9 then
                                            return 24;
                                        else
                                            return 20;
                                        end if;
                                    else
                                        if p.context_hue <= 11 then
                                            return 21;
                                        else
                                            return 20;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if p.scale_delta <= -6 then
                            if p.fine_gb <= 4 then
                                return 23;
                            else
                                if p.texture <= 10 then
                                    if p.wide_gb <= 13 then
                                        return 22;
                                    else
                                        return 20;
                                    end if;
                                else
                                    return 23;
                                end if;
                            end if;
                        else
                            if p.fine_y <= 39 then
                                return 22;
                            else
                                return 20;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.scale_delta <= 0 then
                    if p.wide_rg <= 8 then
                        if p.wide_hue <= 0 then
                            return 24;
                        else
                            if p.fine_y <= 40 then
                                if p.wide_y <= 45 then
                                    if p.broad_hue <= 3 then
                                        if p.fine_y <= 29 then
                                            return 24;
                                        else
                                            if p.broad_rg <= 4 then
                                                return 21;
                                            else
                                                return 24;
                                            end if;
                                        end if;
                                    else
                                        return 19;
                                    end if;
                                else
                                    if p.fine_y <= 36 then
                                        return 23;
                                    else
                                        return 22;
                                    end if;
                                end if;
                            else
                                return 20;
                            end if;
                        end if;
                    else
                        if p.wide_y <= 61 then
                            if p.detail <= -12 then
                                if p.wide_rb <= 19 then
                                    return 18;
                                else
                                    return 20;
                                end if;
                            else
                                if p.wide_y <= 52 then
                                    if p.local_gb <= 4 then
                                        if p.wide_y <= 43 then
                                            return 21;
                                        else
                                            return 20;
                                        end if;
                                    else
                                        return 19;
                                    end if;
                                else
                                    if p.broad_hue <= 8 then
                                        return 21;
                                    else
                                        return 20;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.scale_delta <= -5 then
                                if p.fine_y <= 44 then
                                    return 23;
                                else
                                    if p.texture <= 9 then
                                        if p.context_rb <= 25 then
                                            if p.context_y <= 58 then
                                                return 20;
                                            else
                                                return 22;
                                            end if;
                                        else
                                            return 20;
                                        end if;
                                    else
                                        if p.broad_rb <= 22 then
                                            return 23;
                                        else
                                            return 22;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.fine_y <= 45 then
                                    return 21;
                                else
                                    return 18;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.wide_y <= 31 then
                        return 19;
                    else
                        if p.wide_rb <= 10 then
                            if p.wide_gb <= 3 then
                                return 20;
                            else
                                return 24;
                            end if;
                        else
                            if p.context_rg <= 5 then
                                if p.wide_y <= 52 then
                                    return 20;
                                else
                                    return 22;
                                end if;
                            else
                                return 17;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end;

    function region_llh(p : attributes) return matte_index is
    begin
        if p.scale_delta <= 0 then
            if p.context_rg <= 5 then
                if p.fine_y <= 67 then
                    if p.wide_y <= 52 then
                        if p.fine_y <= 41 then
                            if p.wide_rb <= 9 then
                                return 23;
                            else
                                if p.fine_rb <= 8 then
                                    if p.context_gb <= 1 then
                                        return 20;
                                    else
                                        return 21;
                                    end if;
                                else
                                    return 17;
                                end if;
                            end if;
                        else
                            if p.wide_rb <= 3 then
                                return 7;
                            else
                                if p.wide_rg <= 4 then
                                    return 21;
                                else
                                    return 16;
                                end if;
                            end if;
                        end if;
                    else
                        if p.wide_y <= 95 then
                            if p.fine_y <= 41 then
                                if p.scale_delta <= -2 then
                                    return 22;
                                else
                                    return 21;
                                end if;
                            else
                                if p.wide_hue <= 0 then
                                    if p.local_y <= 48 then
                                        if p.wide_y <= 60 then
                                            if p.wide_gb <= 7 then
                                                return 21;
                                            else
                                                return 24;
                                            end if;
                                        else
                                            return 24;
                                        end if;
                                    else
                                        if p.wide_rb <= 1 then
                                            return 18;
                                        else
                                            return 21;
                                        end if;
                                    end if;
                                else
                                    if p.context_rb <= 5 then
                                        return 22;
                                    else
                                        if p.texture <= 4 then
                                            return 16;
                                        else
                                            if p.texture <= 6 then
                                                return 21;
                                            else
                                                return 16;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        else
                            return 23;
                        end if;
                    end if;
                else
                    if p.context_gb <= 6 then
                        return 10;
                    else
                        return 23;
                    end if;
                end if;
            else
                if p.wide_y <= 62 then
                    if p.fine_y <= 50 then
                        if p.fine_y <= 42 then
                            if p.scale_delta <= -2 then
                                if p.wide_y <= 53 then
                                    return 20;
                                else
                                    if p.broad_y <= 40 then
                                        return 20;
                                    else
                                        return 21;
                                    end if;
                                end if;
                            else
                                if p.broad_hue <= 3 then
                                    if p.wide_rb <= 16 then
                                        return 20;
                                    else
                                        return 18;
                                    end if;
                                else
                                    return 17;
                                end if;
                            end if;
                        else
                            if p.scale_delta <= -5 then
                                if p.fine_rb <= 9 then
                                    return 18;
                                else
                                    if p.wide_rb <= 22 then
                                        return 20;
                                    else
                                        if p.fine_y <= 46 then
                                            return 19;
                                        else
                                            return 17;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.fine_rb <= 9 then
                                    if p.fine_y <= 46 then
                                        if p.local_y <= 44 then
                                            return 18;
                                        else
                                            return 13;
                                        end if;
                                    else
                                        return 13;
                                    end if;
                                else
                                    if p.broad_rb <= 11 then
                                        if p.scale_delta <= -1 then
                                            return 20;
                                        else
                                            return 16;
                                        end if;
                                    else
                                        if p.wide_y <= 47 then
                                            if p.texture <= 2 then
                                                return 15;
                                            else
                                                return 21;
                                            end if;
                                        else
                                            if p.broad_rb <= 14 then
                                                return 15;
                                            else
                                                return 17;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if p.fine_y <= 58 then
                            if p.scale_delta <= -4 then
                                if p.fine_y <= 55 then
                                    if p.context_rg <= 10 then
                                        return 16;
                                    else
                                        if p.context_rb <= 20 then
                                            return 20;
                                        else
                                            return 17;
                                        end if;
                                    end if;
                                else
                                    return 16;
                                end if;
                            else
                                if p.wide_hue <= 2 then
                                    return 18;
                                else
                                    return 13;
                                end if;
                            end if;
                        else
                            if p.fine_rb <= 15 then
                                return 7;
                            else
                                return 13;
                            end if;
                        end if;
                    end if;
                else
                    if p.fine_y <= 46 then
                        if p.scale_delta <= -3 then
                            if p.wide_rb <= 18 then
                                return 21;
                            else
                                if p.local_rb <= 7 then
                                    return 23;
                                else
                                    if p.wide_y <= 72 then
                                        return 22;
                                    else
                                        if p.context_y <= 59 then
                                            if p.fine_gb <= 4 then
                                                return 21;
                                            else
                                                return 20;
                                            end if;
                                        else
                                            if p.fine_gb <= 5 then
                                                return 22;
                                            else
                                                return 20;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.wide_y <= 75 then
                                if p.fine_y <= 41 then
                                    return 21;
                                else
                                    if p.wide_y <= 67 then
                                        return 18;
                                    else
                                        return 20;
                                    end if;
                                end if;
                            else
                                return 19;
                            end if;
                        end if;
                    else
                        if p.context_y <= 91 then
                            if p.fine_y <= 61 then
                                if p.wide_hue <= -1 then
                                    return 23;
                                else
                                    if p.scale_delta <= -3 then
                                        if p.fine_rb <= 16 then
                                            if p.local_rb <= 8 then
                                                return 22;
                                            else
                                                return 18;
                                            end if;
                                        else
                                            if p.scale_delta <= -12 then
                                                return 22;
                                            else
                                                return 17;
                                            end if;
                                        end if;
                                    else
                                        if p.wide_y <= 79 then
                                            if p.wide_rg <= 11 then
                                                return 20;
                                            else
                                                return 16;
                                            end if;
                                        else
                                            return 13;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.wide_y <= 90 then
                                    if p.scale_delta <= -11 then
                                        return 16;
                                    else
                                        return 10;
                                    end if;
                                else
                                    return 10;
                                end if;
                            end if;
                        else
                            if p.fine_y <= 76 then
                                if p.context_y <= 128 then
                                    if p.broad_rg <= 5 then
                                        return 24;
                                    else
                                        return 23;
                                    end if;
                                else
                                    if p.local_y <= 50 then
                                        return 24;
                                    else
                                        return 18;
                                    end if;
                                end if;
                            else
                                if p.wide_y <= 111 then
                                    return 21;
                                else
                                    return 20;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        else
            if p.fine_rb <= 8 then
                if p.texture <= 4 then
                    if p.fine_rb <= 6 then
                        if p.wide_rb <= 2 then
                            if p.broad_y <= 26 then
                                return 21;
                            else
                                return 18;
                            end if;
                        else
                            if p.context_rg <= 2 then
                                return 23;
                            else
                                if p.broad_y <= 33 then
                                    if p.context_hue <= 3 then
                                        if p.context_y <= 31 then
                                            return 16;
                                        else
                                            if p.context_hue <= 1 then
                                                return 20;
                                            else
                                                return 21;
                                            end if;
                                        end if;
                                    else
                                        return 18;
                                    end if;
                                else
                                    if p.context_y <= 36 then
                                        if p.context_y <= 33 then
                                            return 20;
                                        else
                                            return 18;
                                        end if;
                                    else
                                        return 21;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if p.wide_hue <= -3 then
                            return 21;
                        else
                            if p.broad_y <= 35 then
                                if p.context_y <= 32 then
                                    return 20;
                                else
                                    return 16;
                                end if;
                            else
                                return 18;
                            end if;
                        end if;
                    end if;
                else
                    if p.wide_rg <= 9 then
                        if p.broad_y <= 34 then
                            if p.wide_rg <= 0 then
                                return 18;
                            else
                                if p.broad_y <= 33 then
                                    if p.detail <= 12 then
                                        return 20;
                                    else
                                        return 21;
                                    end if;
                                else
                                    return 18;
                                end if;
                            end if;
                        else
                            if p.detail <= 8 then
                                if p.wide_y <= 58 then
                                    if p.wide_rb <= 9 then
                                        if p.local_rb <= 4 then
                                            return 23;
                                        else
                                            if p.local_y <= 53 then
                                                return 18;
                                            else
                                                return 16;
                                            end if;
                                        end if;
                                    else
                                        if p.context_y <= 41 then
                                            if p.broad_y <= 38 then
                                                return 13;
                                            else
                                                return 18;
                                            end if;
                                        else
                                            return 10;
                                        end if;
                                    end if;
                                else
                                    if p.scale_delta <= 2 then
                                        return 21;
                                    else
                                        return 13;
                                    end if;
                                end if;
                            else
                                if p.local_rb <= 6 then
                                    return 20;
                                else
                                    if p.context_y <= 35 then
                                        if p.wide_y <= 36 then
                                            return 13;
                                        else
                                            return 16;
                                        end if;
                                    else
                                        return 10;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if p.context_y <= 31 then
                            return 7;
                        else
                            return 17;
                        end if;
                    end if;
                end if;
            else
                if p.texture <= 4 then
                    if p.wide_hue <= -2 then
                        return 21;
                    else
                        if p.wide_rg <= 8 then
                            if p.texture <= 2 then
                                return 15;
                            else
                                if p.fine_y <= 41 then
                                    if p.context_y <= 36 then
                                        return 19;
                                    else
                                        return 22;
                                    end if;
                                else
                                    return 16;
                                end if;
                            end if;
                        else
                            if p.broad_y <= 37 then
                                return 17;
                            else
                                return 15;
                            end if;
                        end if;
                    end if;
                else
                    if p.fine_y <= 51 then
                        if p.wide_rb <= 19 then
                            if p.wide_rb <= 7 then
                                return 18;
                            else
                                if p.local_y <= 45 then
                                    if p.context_rb <= 8 then
                                        if p.wide_rb <= 12 then
                                            return 19;
                                        else
                                            return 17;
                                        end if;
                                    else
                                        return 13;
                                    end if;
                                else
                                    return 13;
                                end if;
                            end if;
                        else
                            if p.wide_y <= 66 then
                                if p.broad_y <= 48 then
                                    return 20;
                                else
                                    return 16;
                                end if;
                            else
                                return 16;
                            end if;
                        end if;
                    else
                        if p.broad_rg <= 7 then
                            if p.wide_y <= 60 then
                                if p.scale_delta <= 2 then
                                    if p.wide_y <= 45 then
                                        return 18;
                                    else
                                        return 13;
                                    end if;
                                else
                                    if p.wide_y <= 44 then
                                        if p.scale_delta <= 5 then
                                            if p.wide_rb <= 7 then
                                                return 18;
                                            else
                                                return 10;
                                            end if;
                                        else
                                            return 10;
                                        end if;
                                    else
                                        return 10;
                                    end if;
                                end if;
                            else
                                return 16;
                            end if;
                        else
                            if p.fine_y <= 55 then
                                if p.fine_rb <= 13 then
                                    return 9;
                                else
                                    return 18;
                                end if;
                            else
                                return 7;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end;

    function region_lhl(p : attributes) return matte_index is
    begin
        if p.local_y <= 41 then
            if p.scale_delta <= -1 then
                if p.fine_rb <= 12 then
                    if p.wide_hue <= 11 then
                        if p.scale_delta <= -2 then
                            if p.context_y <= 48 then
                                return 22;
                            else
                                if p.wide_y <= 66 then
                                    return 20;
                                else
                                    return 22;
                                end if;
                            end if;
                        else
                            return 22;
                        end if;
                    else
                        if p.detail <= -1 then
                            return 22;
                        else
                            return 19;
                        end if;
                    end if;
                else
                    if p.scale_delta <= -10 then
                        if p.wide_y <= 81 then
                            return 22;
                        else
                            return 20;
                        end if;
                    else
                        if p.broad_y <= 47 then
                            if p.wide_y <= 65 then
                                if p.context_rb <= 18 then
                                    if p.fine_y <= 40 then
                                        return 22;
                                    else
                                        return 19;
                                    end if;
                                else
                                    return 22;
                                end if;
                            else
                                if p.wide_rb <= 34 then
                                    return 16;
                                else
                                    return 19;
                                end if;
                            end if;
                        else
                            if p.fine_rg <= 10 then
                                return 19;
                            else
                                if p.wide_y <= 67 then
                                    if p.wide_rb <= 27 then
                                        if p.context_rb <= 21 then
                                            return 19;
                                        else
                                            if p.context_y <= 54 then
                                                return 14;
                                            else
                                                return 19;
                                            end if;
                                        end if;
                                    else
                                        return 20;
                                    end if;
                                else
                                    if p.context_y <= 52 then
                                        return 17;
                                    else
                                        if p.fine_y <= 50 then
                                            return 19;
                                        else
                                            return 17;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.fine_y <= 33 then
                    if p.scale_delta <= 2 then
                        if p.wide_hue <= 8 then
                            return 22;
                        else
                            return 19;
                        end if;
                    else
                        return 17;
                    end if;
                else
                    if p.wide_y <= 41 then
                        if p.broad_rg <= 4 then
                            return 18;
                        else
                            return 15;
                        end if;
                    else
                        if p.wide_rg <= 10 then
                            if p.wide_hue <= 4 then
                                return 20;
                            else
                                return 17;
                            end if;
                        else
                            if p.wide_rg <= 12 then
                                if p.wide_y <= 47 then
                                    return 17;
                                else
                                    return 15;
                                end if;
                            else
                                if p.local_y <= 38 then
                                    return 19;
                                else
                                    return 17;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        else
            if p.wide_gb <= 7 then
                if p.local_rb <= 27 then
                    if p.wide_hue <= 4 then
                        if p.local_y <= 49 then
                            if p.context_hue <= 2 then
                                if p.scale_delta <= -6 then
                                    return 8;
                                else
                                    if p.scale_delta <= 3 then
                                        if p.wide_hue <= 3 then
                                            if p.wide_y <= 56 then
                                                return 20;
                                            else
                                                return 19;
                                            end if;
                                        else
                                            return 17;
                                        end if;
                                    else
                                        return 16;
                                    end if;
                                end if;
                            else
                                if p.wide_y <= 43 then
                                    if p.broad_hue <= 2 then
                                        return 19;
                                    else
                                        return 15;
                                    end if;
                                else
                                    if p.fine_y <= 50 then
                                        if p.local_rg <= 9 then
                                            return 20;
                                        else
                                            return 19;
                                        end if;
                                    else
                                        return 16;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.local_rg <= 12 then
                                if p.scale_delta <= -1 then
                                    if p.wide_y <= 58 then
                                        if p.fine_rg <= 6 then
                                            return 21;
                                        else
                                            return 18;
                                        end if;
                                    else
                                        if p.wide_rb <= 15 then
                                            return 20;
                                        else
                                            return 13;
                                        end if;
                                    end if;
                                else
                                    if p.scale_delta <= 4 then
                                        if p.wide_rb <= 16 then
                                            if p.wide_y <= 55 then
                                                return 16;
                                            else
                                                return 19;
                                            end if;
                                        else
                                            return 15;
                                        end if;
                                    else
                                        if p.texture <= 6 then
                                            return 16;
                                        else
                                            return 13;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.wide_y <= 57 then
                                    if p.fine_gb <= 7 then
                                        return 15;
                                    else
                                        return 14;
                                    end if;
                                else
                                    if p.fine_rg <= 7 then
                                        return 8;
                                    else
                                        return 19;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if p.broad_hue <= 9 then
                            if p.texture <= 5 then
                                if p.broad_y <= 33 then
                                    return 20;
                                else
                                    if p.wide_y <= 61 then
                                        if p.texture <= 3 then
                                            if p.local_rb <= 22 then
                                                return 15;
                                            else
                                                return 12;
                                            end if;
                                        else
                                            return 15;
                                        end if;
                                    else
                                        return 19;
                                    end if;
                                end if;
                            else
                                if p.context_hue <= 5 then
                                    if p.local_y <= 46 then
                                        return 17;
                                    else
                                        if p.local_rb <= 16 then
                                            if p.context_y <= 51 then
                                                return 13;
                                            else
                                                return 9;
                                            end if;
                                        else
                                            return 15;
                                        end if;
                                    end if;
                                else
                                    if p.context_y <= 52 then
                                        return 21;
                                    else
                                        return 16;
                                    end if;
                                end if;
                            end if;
                        else
                            return 19;
                        end if;
                    end if;
                else
                    if p.wide_rb <= 10 then
                        if p.wide_rg <= 1 then
                            return 15;
                        else
                            return 6;
                        end if;
                    else
                        if p.context_rg <= 9 then
                            if p.local_y <= 63 then
                                return 19;
                            else
                                return 15;
                            end if;
                        else
                            if p.wide_y <= 60 then
                                if p.local_y <= 57 then
                                    return 15;
                                else
                                    return 11;
                                end if;
                            else
                                return 19;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.fine_rb <= 15 then
                    if p.wide_hue <= 1 then
                        if p.wide_rb <= 7 then
                            return 21;
                        else
                            return 23;
                        end if;
                    else
                        if p.fine_y <= 40 then
                            if p.context_hue <= 4 then
                                if p.local_y <= 49 then
                                    return 22;
                                else
                                    return 20;
                                end if;
                            else
                                if p.wide_y <= 65 then
                                    return 17;
                                else
                                    return 19;
                                end if;
                            end if;
                        else
                            if p.wide_y <= 65 then
                                if p.fine_y <= 51 then
                                    if p.context_rb <= 13 then
                                        return 19;
                                    else
                                        return 17;
                                    end if;
                                else
                                    return 16;
                                end if;
                            else
                                if p.context_rg <= 19 then
                                    if p.fine_y <= 46 then
                                        if p.broad_gb <= 4 then
                                            return 20;
                                        else
                                            if p.wide_rb <= 25 then
                                                return 21;
                                            else
                                                return 19;
                                            end if;
                                        end if;
                                    else
                                        if p.texture <= 9 then
                                            if p.local_rb <= 17 then
                                                return 18;
                                            else
                                                return 20;
                                            end if;
                                        else
                                            return 20;
                                        end if;
                                    end if;
                                else
                                    return 23;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.scale_delta <= -12 then
                        if p.wide_y <= 74 then
                            if p.local_rg <= 13 then
                                return 23;
                            else
                                return 20;
                            end if;
                        else
                            if p.wide_y <= 92 then
                                if p.context_rb <= 41 then
                                    return 19;
                                else
                                    return 22;
                                end if;
                            else
                                return 14;
                            end if;
                        end if;
                    else
                        if p.fine_rb <= 17 then
                            if p.context_rg <= 22 then
                                if p.fine_y <= 52 then
                                    if p.wide_hue <= 1 then
                                        return 23;
                                    else
                                        if p.texture <= 4 then
                                            if p.fine_y <= 43 then
                                                return 19;
                                            else
                                                return 15;
                                            end if;
                                        else
                                            if p.wide_hue <= 5 then
                                                return 17;
                                            else
                                                return 19;
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if p.wide_y <= 63 then
                                        return 13;
                                    else
                                        return 16;
                                    end if;
                                end if;
                            else
                                return 23;
                            end if;
                        else
                            if p.fine_hue <= 8 then
                                if p.fine_y <= 53 then
                                    if p.texture <= 5 then
                                        if p.wide_rb <= 25 then
                                            if p.wide_y <= 57 then
                                                return 15;
                                            else
                                                return 19;
                                            end if;
                                        else
                                            if p.local_y <= 52 then
                                                return 15;
                                            else
                                                return 14;
                                            end if;
                                        end if;
                                    else
                                        if p.scale_delta <= -11 then
                                            return 22;
                                        else
                                            return 17;
                                        end if;
                                    end if;
                                else
                                    if p.scale_delta <= -5 then
                                        if p.wide_rg <= 31 then
                                            if p.wide_rg <= 17 then
                                                return 19;
                                            else
                                                return 17;
                                            end if;
                                        else
                                            return 14;
                                        end if;
                                    else
                                        if p.fine_gb <= 7 then
                                            if p.context_gb <= 8 then
                                                return 19;
                                            else
                                                return 14;
                                            end if;
                                        else
                                            return 15;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.context_gb <= 8 then
                                    if p.context_y <= 48 then
                                        return 20;
                                    else
                                        if p.scale_delta <= -3 then
                                            return 19;
                                        else
                                            if p.wide_rb <= 29 then
                                                return 19;
                                            else
                                                return 15;
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if p.wide_y <= 63 then
                                        return 15;
                                    else
                                        if p.wide_rb <= 36 then
                                            if p.scale_delta <= -5 then
                                                return 19;
                                            else
                                                return 15;
                                            end if;
                                        else
                                            return 14;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end;

    function region_lhh(p : attributes) return matte_index is
    begin
        if p.broad_hue <= 6 then
            if p.context_hue <= -2 then
                if p.fine_rb <= 19 then
                    return 21;
                else
                    return 16;
                end if;
            else
                if p.scale_delta <= -7 then
                    if p.context_rb <= 24 then
                        if p.fine_y <= 70 then
                            if p.detail <= -8 then
                                return 9;
                            else
                                return 13;
                            end if;
                        else
                            return 2;
                        end if;
                    else
                        if p.scale_delta <= -11 then
                            if p.broad_rb <= 30 then
                                if p.context_y <= 79 then
                                    return 15;
                                else
                                    if p.fine_y <= 65 then
                                        return 20;
                                    else
                                        return 16;
                                    end if;
                                end if;
                            else
                                return 13;
                            end if;
                        else
                            if p.wide_rg <= 15 then
                                return 16;
                            else
                                if p.broad_rb <= 26 then
                                    return 9;
                                else
                                    return 15;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.local_rb <= 22 then
                        if p.texture <= 11 then
                            if p.wide_y <= 90 then
                                if p.fine_y <= 65 then
                                    if p.fine_rg <= 13 then
                                        if p.fine_rb <= 17 then
                                            if p.wide_hue <= 4 then
                                                return 13;
                                            else
                                                return 9;
                                            end if;
                                        else
                                            return 9;
                                        end if;
                                    else
                                        return 15;
                                    end if;
                                else
                                    if p.context_y <= 68 then
                                        if p.broad_y <= 59 then
                                            return 4;
                                        else
                                            if p.context_rb <= 16 then
                                                return 13;
                                            else
                                                return 5;
                                            end if;
                                        end if;
                                    else
                                        return 13;
                                    end if;
                                end if;
                            else
                                return 19;
                            end if;
                        else
                            return 16;
                        end if;
                    else
                        if p.local_y <= 62 then
                            if p.wide_y <= 54 then
                                return 12;
                            else
                                if p.wide_rg <= 7 then
                                    return 19;
                                else
                                    if p.wide_rg <= 15 then
                                        return 15;
                                    else
                                        return 12;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.wide_rb <= 14 then
                                return 8;
                            else
                                if p.context_gb <= 9 then
                                    if p.wide_rg <= 12 then
                                        return 12;
                                    else
                                        return 14;
                                    end if;
                                else
                                    if p.context_y <= 72 then
                                        return 9;
                                    else
                                        if p.wide_rg <= 18 then
                                            return 9;
                                        else
                                            return 14;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        else
            if p.broad_gb <= 9 then
                if p.wide_y <= 76 then
                    if p.broad_hue <= 16 then
                        if p.broad_gb <= 6 then
                            return 14;
                        else
                            if p.scale_delta <= 0 then
                                if p.wide_y <= 62 then
                                    return 12;
                                else
                                    return 15;
                                end if;
                            else
                                return 12;
                            end if;
                        end if;
                    else
                        return 11;
                    end if;
                else
                    if p.local_y <= 59 then
                        if p.wide_rb <= 38 then
                            if p.texture <= 5 then
                                if p.fine_y <= 58 then
                                    return 19;
                                else
                                    if p.wide_rg <= 18 then
                                        return 17;
                                    else
                                        return 15;
                                    end if;
                                end if;
                            else
                                if p.broad_hue <= 8 then
                                    if p.fine_y <= 66 then
                                        return 19;
                                    else
                                        return 13;
                                    end if;
                                else
                                    return 19;
                                end if;
                            end if;
                        else
                            return 14;
                        end if;
                    else
                        if p.local_y <= 65 then
                            if p.wide_rg <= 19 then
                                if p.detail <= -11 then
                                    if p.context_rg <= 16 then
                                        return 5;
                                    else
                                        return 17;
                                    end if;
                                else
                                    if p.context_y <= 83 then
                                        return 17;
                                    else
                                        if p.context_hue <= 5 then
                                            return 16;
                                        else
                                            return 19;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.fine_rg <= 22 then
                                    return 14;
                                else
                                    return 15;
                                end if;
                            end if;
                        else
                            if p.wide_y <= 90 then
                                return 15;
                            else
                                if p.wide_rg <= 14 then
                                    if p.broad_y <= 78 then
                                        return 17;
                                    else
                                        return 14;
                                    end if;
                                else
                                    return 14;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.local_y <= 51 then
                    if p.wide_y <= 73 then
                        if p.broad_rb <= 35 then
                            return 15;
                        else
                            if p.local_rb <= 24 then
                                return 23;
                            else
                                return 20;
                            end if;
                        end if;
                    else
                        if p.scale_delta <= -17 then
                            return 19;
                        else
                            return 15;
                        end if;
                    end if;
                else
                    if p.fine_gb <= 14 then
                        if p.wide_y <= 114 then
                            if p.fine_y <= 69 then
                                if p.broad_gb <= 12 then
                                    if p.wide_y <= 62 then
                                        if p.context_gb <= 12 then
                                            if p.broad_y <= 67 then
                                                return 12;
                                            else
                                                return 11;
                                            end if;
                                        else
                                            return 15;
                                        end if;
                                    else
                                        if p.context_gb <= 10 then
                                            if p.wide_rg <= 18 then
                                                return 17;
                                            else
                                                return 14;
                                            end if;
                                        else
                                            if p.context_y <= 84 then
                                                return 14;
                                            else
                                                return 12;
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if p.wide_gb <= 14 then
                                        if p.broad_rg <= 26 then
                                            if p.local_y <= 58 then
                                                return 17;
                                            else
                                                return 15;
                                            end if;
                                        else
                                            if p.local_rb <= 27 then
                                                return 22;
                                            else
                                                return 19;
                                            end if;
                                        end if;
                                    else
                                        if p.fine_y <= 65 then
                                            return 14;
                                        else
                                            return 12;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.wide_rg <= 22 then
                                    if p.local_rb <= 37 then
                                        if p.scale_delta <= -3 then
                                            if p.wide_rb <= 23 then
                                                return 17;
                                            else
                                                return 14;
                                            end if;
                                        else
                                            if p.broad_rg <= 19 then
                                                return 9;
                                            else
                                                return 12;
                                            end if;
                                        end if;
                                    else
                                        if p.wide_y <= 72 then
                                            if p.context_rb <= 39 then
                                                return 11;
                                            else
                                                return 14;
                                            end if;
                                        else
                                            return 14;
                                        end if;
                                    end if;
                                else
                                    if p.broad_hue <= 15 then
                                        if p.wide_gb <= 15 then
                                            return 12;
                                        else
                                            return 8;
                                        end if;
                                    else
                                        if p.wide_rg <= 36 then
                                            if p.wide_y <= 85 then
                                                return 12;
                                            else
                                                return 14;
                                            end if;
                                        else
                                            return 8;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.broad_rg <= 33 then
                                if p.local_y <= 65 then
                                    return 17;
                                else
                                    if p.local_rb <= 33 then
                                        return 14;
                                    else
                                        return 17;
                                    end if;
                                end if;
                            else
                                return 14;
                            end if;
                        end if;
                    else
                        if p.wide_rb <= 36 then
                            if p.texture <= 5 then
                                return 6;
                            else
                                return 14;
                            end if;
                        else
                            return 6;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end;

    function region_hll(p : attributes) return matte_index is
    begin
        if p.fine_y <= 82 then
            if p.fine_y <= 58 then
                if p.wide_y <= 68 then
                    if p.local_rb <= 27 then
                        if p.texture <= 4 then
                            return 18;
                        else
                            return 13;
                        end if;
                    else
                        return 12;
                    end if;
                else
                    return 21;
                end if;
            else
                if p.fine_rg <= 11 then
                    if p.wide_y <= 99 then
                        if p.fine_gb <= 8 then
                            if p.fine_rg <= 7 then
                                if p.wide_rg <= 6 then
                                    if p.wide_rg <= 2 then
                                        return 7;
                                    else
                                        if p.context_rb <= 4 then
                                            return 18;
                                        else
                                            return 10;
                                        end if;
                                    end if;
                                else
                                    return 13;
                                end if;
                            else
                                if p.fine_y <= 61 then
                                    return 9;
                                else
                                    return 7;
                                end if;
                            end if;
                        else
                            if p.context_y <= 64 then
                                return 18;
                            else
                                return 10;
                            end if;
                        end if;
                    else
                        if p.local_rb <= 12 then
                            return 23;
                        else
                            return 18;
                        end if;
                    end if;
                else
                    if p.local_rg <= 21 then
                        if p.fine_y <= 69 then
                            return 14;
                        else
                            return 9;
                        end if;
                    else
                        return 8;
                    end if;
                end if;
            end if;
        else
            if p.wide_hue <= 2 then
                if p.local_rb <= 8 then
                    return 16;
                else
                    if p.wide_gb <= 4 then
                        if p.local_y <= 134 then
                            if p.local_rb <= 13 then
                                return 10;
                            else
                                return 4;
                            end if;
                        else
                            return 1;
                        end if;
                    else
                        if p.context_y <= 55 then
                            return 16;
                        else
                            if p.fine_gb <= 7 then
                                if p.scale_delta <= -2 then
                                    return 1;
                                else
                                    if p.scale_delta <= 13 then
                                        return 10;
                                    else
                                        return 13;
                                    end if;
                                end if;
                            else
                                return 4;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.broad_y <= 80 then
                    if p.fine_y <= 94 then
                        return 10;
                    else
                        if p.context_gb <= 2 then
                            return 7;
                        else
                            return 2;
                        end if;
                    end if;
                else
                    if p.context_rg <= 6 then
                        return 2;
                    else
                        return 1;
                    end if;
                end if;
            end if;
        end if;
    end;

    function region_hlh(p : attributes) return matte_index is
    begin
        if p.broad_y <= 129 then
            if p.wide_hue <= -6 then
                if p.wide_gb <= 8 then
                    if p.local_y <= 108 then
                        if p.wide_y <= 111 then
                            if p.context_hue <= -9 then
                                return 7;
                            else
                                return 16;
                            end if;
                        else
                            return 4;
                        end if;
                    else
                        if p.broad_y <= 121 then
                            if p.context_y <= 95 then
                                return 4;
                            else
                                return 7;
                            end if;
                        else
                            return 1;
                        end if;
                    end if;
                else
                    if p.fine_rg <= 5 then
                        if p.wide_rg <= -10 then
                            return 21;
                        else
                            return 24;
                        end if;
                    else
                        if p.context_y <= 141 then
                            if p.broad_gb <= 15 then
                                if p.context_rg <= 0 then
                                    return 4;
                                else
                                    if p.broad_y <= 105 then
                                        return 21;
                                    else
                                        if p.local_rg <= 5 then
                                            return 16;
                                        else
                                            if p.context_rb <= 28 then
                                                return 7;
                                            else
                                                return 16;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.local_y <= 136 then
                                    return 2;
                                else
                                    return 7;
                                end if;
                            end if;
                        else
                            if p.context_y <= 160 then
                                if p.context_y <= 156 then
                                    if p.context_y <= 146 then
                                        return 18;
                                    else
                                        return 21;
                                    end if;
                                else
                                    return 18;
                                end if;
                            else
                                if p.broad_y <= 124 then
                                    return 7;
                                else
                                    return 2;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.broad_hue <= -2 then
                    if p.scale_delta <= -2 then
                        if p.scale_delta <= -8 then
                            if p.local_y <= 86 then
                                return 10;
                            else
                                return 4;
                            end if;
                        else
                            return 1;
                        end if;
                    else
                        if p.wide_hue <= 0 then
                            if p.context_rb <= 11 then
                                if p.texture <= 2 then
                                    return 1;
                                else
                                    if p.broad_y <= 91 then
                                        return 7;
                                    else
                                        return 2;
                                    end if;
                                end if;
                            else
                                if p.fine_y <= 101 then
                                    if p.wide_rb <= 12 then
                                        return 10;
                                    else
                                        return 4;
                                    end if;
                                else
                                    if p.context_y <= 119 then
                                        if p.broad_rb <= 19 then
                                            return 2;
                                        else
                                            return 1;
                                        end if;
                                    else
                                        return 7;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.broad_rb <= 9 then
                                return 2;
                            else
                                if p.wide_y <= 104 then
                                    if p.context_rb <= 5 then
                                        if p.local_y <= 150 then
                                            return 4;
                                        else
                                            return 1;
                                        end if;
                                    else
                                        return 1;
                                    end if;
                                else
                                    return 2;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.texture <= 2 then
                        return 1;
                    else
                        if p.context_rb <= 13 then
                            if p.context_rg <= 5 then
                                if p.scale_delta <= -2 then
                                    if p.broad_rb <= 11 then
                                        return 1;
                                    else
                                        if p.broad_y <= 92 then
                                            return 10;
                                        else
                                            return 1;
                                        end if;
                                    end if;
                                else
                                    if p.fine_gb <= 6 then
                                        if p.context_y <= 95 then
                                            if p.wide_y <= 98 then
                                                return 10;
                                            else
                                                return 16;
                                            end if;
                                        else
                                            return 2;
                                        end if;
                                    else
                                        if p.wide_rb <= 11 then
                                            if p.scale_delta <= 18 then
                                                return 2;
                                            else
                                                return 1;
                                            end if;
                                        else
                                            if p.context_y <= 93 then
                                                return 10;
                                            else
                                                return 2;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.wide_y <= 48 then
                                    return 1;
                                else
                                    if p.context_y <= 100 then
                                        if p.broad_hue <= 0 then
                                            if p.wide_y <= 102 then
                                                return 10;
                                            else
                                                return 4;
                                            end if;
                                        else
                                            if p.wide_y <= 78 then
                                                return 18;
                                            else
                                                return 10;
                                            end if;
                                        end if;
                                    else
                                        if p.wide_y <= 125 then
                                            if p.wide_y <= 96 then
                                                return 10;
                                            else
                                                return 2;
                                            end if;
                                        else
                                            return 4;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.wide_rb <= 27 then
                                if p.broad_rb <= 12 then
                                    return 7;
                                else
                                    if p.wide_rb <= 15 then
                                        if p.local_y <= 94 then
                                            if p.wide_hue <= -2 then
                                                return 2;
                                            else
                                                return 10;
                                            end if;
                                        else
                                            return 2;
                                        end if;
                                    else
                                        if p.scale_delta <= -7 then
                                            if p.fine_rb <= 29 then
                                                return 7;
                                            else
                                                return 9;
                                            end if;
                                        else
                                            return 1;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.fine_gb <= 10 then
                                    return 13;
                                else
                                    return 9;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        else
            if p.fine_rg <= 11 then
                if p.local_y <= 109 then
                    if p.local_rb <= 20 then
                        return 13;
                    else
                        return 2;
                    end if;
                else
                    if p.context_y <= 144 then
                        if p.wide_gb <= 16 then
                            if p.context_hue <= 0 then
                                if p.detail <= -15 then
                                    return 2;
                                else
                                    if p.fine_rg <= 9 then
                                        return 1;
                                    else
                                        if p.wide_rb <= 8 then
                                            return 1;
                                        else
                                            if p.wide_hue <= 0 then
                                                return 2;
                                            else
                                                return 1;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.scale_delta <= 1 then
                                    return 23;
                                else
                                    if p.context_y <= 113 then
                                        if p.wide_rb <= 25 then
                                            return 1;
                                        else
                                            return 5;
                                        end if;
                                    else
                                        return 1;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.fine_y <= 156 then
                                return 4;
                            else
                                return 2;
                            end if;
                        end if;
                    else
                        if p.broad_y <= 135 then
                            return 2;
                        else
                            if p.wide_gb <= 23 then
                                if p.local_y <= 191 then
                                    if p.wide_y <= 184 then
                                        return 1;
                                    else
                                        if p.fine_y <= 150 then
                                            return 1;
                                        else
                                            return 4;
                                        end if;
                                    end if;
                                else
                                    return 1;
                                end if;
                            else
                                return 2;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if p.local_y <= 188 then
                    if p.fine_y <= 154 then
                        if p.wide_gb <= 13 then
                            if p.fine_rg <= 19 then
                                if p.context_gb <= 9 then
                                    return 1;
                                else
                                    if p.fine_y <= 119 then
                                        return 5;
                                    else
                                        return 1;
                                    end if;
                                end if;
                            else
                                if p.fine_y <= 114 then
                                    return 14;
                                else
                                    if p.wide_y <= 170 then
                                        return 5;
                                    else
                                        return 8;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.fine_hue <= -1 then
                                if p.wide_rb <= 20 then
                                    if p.wide_rg <= -5 then
                                        return 2;
                                    else
                                        return 21;
                                    end if;
                                else
                                    if p.local_rb <= 40 then
                                        return 2;
                                    else
                                        return 7;
                                    end if;
                                end if;
                            else
                                if p.local_rb <= 27 then
                                    if p.detail <= -2 then
                                        return 10;
                                    else
                                        return 16;
                                    end if;
                                else
                                    if p.local_rg <= 29 then
                                        return 7;
                                    else
                                        return 9;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if p.context_y <= 154 then
                            if p.texture <= 6 then
                                if p.context_gb <= 11 then
                                    return 21;
                                else
                                    return 1;
                                end if;
                            else
                                if p.wide_y <= 77 then
                                    return 1;
                                else
                                    if p.wide_rg <= 9 then
                                        if p.fine_y <= 157 then
                                            if p.context_y <= 138 then
                                                return 2;
                                            else
                                                return 10;
                                            end if;
                                        else
                                            return 2;
                                        end if;
                                    else
                                        return 1;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.wide_gb <= 12 then
                                if p.context_y <= 159 then
                                    return 1;
                                else
                                    if p.scale_delta <= -10 then
                                        return 2;
                                    else
                                        return 1;
                                    end if;
                                end if;
                            else
                                if p.fine_hue <= 2 then
                                    if p.wide_rb <= 37 then
                                        if p.wide_y <= 145 then
                                            return 1;
                                        else
                                            return 2;
                                        end if;
                                    else
                                        return 1;
                                    end if;
                                else
                                    if p.context_rb <= 36 then
                                        if p.wide_rb <= 31 then
                                            if p.wide_rb <= 13 then
                                                return 4;
                                            else
                                                return 2;
                                            end if;
                                        else
                                            if p.wide_rb <= 35 then
                                                return 10;
                                            else
                                                return 4;
                                            end if;
                                        end if;
                                    else
                                        return 1;
                                    end if;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.scale_delta <= 0 then
                        if p.fine_rg <= 16 then
                            if p.wide_y <= 215 then
                                if p.fine_hue <= 1 then
                                    return 1;
                                else
                                    return 2;
                                end if;
                            else
                                if p.context_hue <= -5 then
                                    return 1;
                                else
                                    return 4;
                                end if;
                            end if;
                        else
                            if p.wide_y <= 217 then
                                if p.broad_gb <= 15 then
                                    if p.fine_hue <= 2 then
                                        return 2;
                                    else
                                        return 4;
                                    end if;
                                else
                                    if p.fine_y <= 200 then
                                        if p.wide_rb <= 37 then
                                            if p.wide_rg <= 14 then
                                                return 2;
                                            else
                                                return 4;
                                            end if;
                                        else
                                            return 1;
                                        end if;
                                    else
                                        return 1;
                                    end if;
                                end if;
                            else
                                if p.context_y <= 218 then
                                    return 1;
                                else
                                    return 4;
                                end if;
                            end if;
                        end if;
                    else
                        if p.fine_gb <= 14 then
                            if p.wide_hue <= -3 then
                                if p.scale_delta <= 10 then
                                    return 4;
                                else
                                    return 1;
                                end if;
                            else
                                if p.broad_gb <= 12 then
                                    return 7;
                                else
                                    return 2;
                                end if;
                            end if;
                        else
                            if p.broad_gb <= 15 then
                                if p.texture <= 8 then
                                    return 2;
                                else
                                    return 1;
                                end if;
                            else
                                return 1;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end;

    function region_hhl(p : attributes) return matte_index is
    begin
        if p.broad_y <= 156 then
            if p.fine_gb <= 5 then
                if p.texture <= 7 then
                    if p.broad_gb <= 3 then
                        return 23;
                    else
                        if p.local_y <= 84 then
                            return 16;
                        else
                            return 18;
                        end if;
                    end if;
                else
                    if p.local_y <= 104 then
                        if p.wide_y <= 112 then
                            if p.context_y <= 62 then
                                return 16;
                            else
                                return 10;
                            end if;
                        else
                            return 18;
                        end if;
                    else
                        return 4;
                    end if;
                end if;
            else
                if p.local_y <= 83 then
                    if p.broad_hue <= 7 then
                        if p.wide_y <= 46 then
                            return 6;
                        else
                            if p.broad_y <= 52 then
                                return 14;
                            else
                                if p.scale_delta <= 4 then
                                    if p.texture <= 9 then
                                        if p.context_y <= 95 then
                                            if p.scale_delta <= -7 then
                                                return 14;
                                            else
                                                return 9;
                                            end if;
                                        else
                                            return 1;
                                        end if;
                                    else
                                        if p.local_gb <= 12 then
                                            if p.context_rg <= 22 then
                                                return 13;
                                            else
                                                return 9;
                                            end if;
                                        else
                                            return 9;
                                        end if;
                                    end if;
                                else
                                    if p.context_y <= 53 then
                                        if p.fine_rg <= 15 then
                                            return 13;
                                        else
                                            return 8;
                                        end if;
                                    else
                                        if p.local_rb <= 26 then
                                            return 5;
                                        else
                                            if p.texture <= 8 then
                                                return 8;
                                            else
                                                return 9;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if p.fine_gb <= 10 then
                            if p.context_hue <= 5 then
                                if p.wide_rb <= 23 then
                                    return 14;
                                else
                                    return 5;
                                end if;
                            else
                                if p.wide_y <= 76 then
                                    return 12;
                                else
                                    if p.wide_rg <= 13 then
                                        return 17;
                                    else
                                        if p.broad_gb <= 8 then
                                            return 15;
                                        else
                                            return 14;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.texture <= 8 then
                                return 8;
                            else
                                if p.local_rb <= 34 then
                                    return 15;
                                else
                                    return 8;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if p.scale_delta <= 18 then
                        if p.local_rg <= 9 then
                            if p.broad_y <= 100 then
                                if p.fine_y <= 80 then
                                    return 9;
                                else
                                    if p.wide_y <= 92 then
                                        return 1;
                                    else
                                        return 2;
                                    end if;
                                end if;
                            else
                                if p.context_gb <= 9 then
                                    return 13;
                                else
                                    if p.wide_rb <= 27 then
                                        return 1;
                                    else
                                        return 13;
                                    end if;
                                end if;
                            end if;
                        else
                            if p.wide_y <= 174 then
                                if p.wide_rg <= 15 then
                                    if p.wide_rb <= 18 then
                                        if p.broad_y <= 105 then
                                            if p.fine_y <= 69 then
                                                return 9;
                                            else
                                                return 5;
                                            end if;
                                        else
                                            return 13;
                                        end if;
                                    else
                                        if p.fine_rb <= 27 then
                                            if p.broad_y <= 78 then
                                                return 9;
                                            else
                                                return 2;
                                            end if;
                                        else
                                            if p.local_rg <= 24 then
                                                return 5;
                                            else
                                                return 12;
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if p.fine_gb <= 8 then
                                        return 15;
                                    else
                                        if p.fine_y <= 82 then
                                            if p.texture <= 7 then
                                                return 8;
                                            else
                                                return 9;
                                            end if;
                                        else
                                            if p.scale_delta <= -1 then
                                                return 9;
                                            else
                                                return 5;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.wide_y <= 183 then
                                    if p.broad_y <= 142 then
                                        return 16;
                                    else
                                        return 4;
                                    end if;
                                else
                                    return 16;
                                end if;
                            end if;
                        end if;
                    else
                        if p.wide_y <= 100 then
                            if p.local_gb <= 12 then
                                return 13;
                            else
                                return 8;
                            end if;
                        else
                            return 23;
                        end if;
                    end if;
                end if;
            end if;
        else
            if p.scale_delta <= 11 then
                if p.local_rb <= 22 then
                    if p.wide_y <= 208 then
                        return 2;
                    else
                        return 1;
                    end if;
                else
                    if p.fine_gb <= 14 then
                        if p.wide_rb <= 31 then
                            if p.scale_delta <= 4 then
                                if p.texture <= 9 then
                                    return 4;
                                else
                                    if p.wide_rg <= -2 then
                                        return 4;
                                    else
                                        if p.local_rg <= 16 then
                                            return 2;
                                        else
                                            return 1;
                                        end if;
                                    end if;
                                end if;
                            else
                                if p.fine_rg <= 16 then
                                    return 7;
                                else
                                    return 4;
                                end if;
                            end if;
                        else
                            if p.wide_y <= 183 then
                                return 4;
                            else
                                return 16;
                            end if;
                        end if;
                    else
                        if p.scale_delta <= 5 then
                            return 4;
                        else
                            return 1;
                        end if;
                    end if;
                end if;
            else
                return 1;
            end if;
        end if;
    end;

    function region_hhh(p : attributes) return matte_index is
    begin
        if p.fine_gb <= 12 then
            if p.local_y <= 74 then
                if p.wide_y <= 118 then
                    if p.wide_gb <= 10 then
                        if p.wide_y <= 63 then
                            if p.wide_y <= 54 then
                                return 6;
                            else
                                return 11;
                            end if;
                        else
                            if p.broad_y <= 80 then
                                return 14;
                            else
                                return 8;
                            end if;
                        end if;
                    else
                        if p.wide_y <= 80 then
                            if p.context_rb <= 37 then
                                return 11;
                            else
                                return 6;
                            end if;
                        else
                            if p.context_hue <= 22 then
                                if p.context_y <= 71 then
                                    return 6;
                                else
                                    return 12;
                                end if;
                            else
                                return 8;
                            end if;
                        end if;
                    end if;
                else
                    if p.fine_rg <= 32 then
                        if p.wide_rb <= 29 then
                            return 17;
                        else
                            return 14;
                        end if;
                    else
                        return 8;
                    end if;
                end if;
            else
                if p.fine_gb <= 10 then
                    if p.fine_rb <= 39 then
                        if p.fine_gb <= 9 then
                            if p.wide_rb <= 27 then
                                return 11;
                            else
                                if p.local_y <= 85 then
                                    return 14;
                                else
                                    return 8;
                                end if;
                            end if;
                        else
                            if p.context_gb <= 11 then
                                return 11;
                            else
                                return 6;
                            end if;
                        end if;
                    else
                        return 8;
                    end if;
                else
                    if p.fine_y <= 76 then
                        if p.context_hue <= 16 then
                            if p.wide_rb <= 30 then
                                if p.wide_rg <= 11 then
                                    return 6;
                                else
                                    if p.local_y <= 81 then
                                        return 12;
                                    else
                                        return 8;
                                    end if;
                                end if;
                            else
                                if p.context_y <= 72 then
                                    return 6;
                                else
                                    if p.wide_y <= 75 then
                                        return 6;
                                    else
                                        return 12;
                                    end if;
                                end if;
                            end if;
                        else
                            return 14;
                        end if;
                    else
                        if p.wide_rg <= 26 then
                            if p.local_y <= 83 then
                                if p.wide_rg <= 13 then
                                    if p.local_rb <= 42 then
                                        return 17;
                                    else
                                        return 8;
                                    end if;
                                else
                                    return 8;
                                end if;
                            else
                                return 8;
                            end if;
                        else
                            return 6;
                        end if;
                    end if;
                end if;
            end if;
        else
            if p.fine_gb <= 17 then
                if p.scale_delta <= -3 then
                    if p.fine_rg <= 32 then
                        if p.scale_delta <= -12 then
                            return 11;
                        else
                            if p.context_rg <= 22 then
                                return 6;
                            else
                                return 8;
                            end if;
                        end if;
                    else
                        if p.wide_hue <= 18 then
                            if p.wide_gb <= 16 then
                                if p.wide_rg <= 19 then
                                    return 8;
                                else
                                    return 6;
                                end if;
                            else
                                if p.texture <= 9 then
                                    return 8;
                                else
                                    return 14;
                                end if;
                            end if;
                        else
                            return 6;
                        end if;
                    end if;
                else
                    if p.fine_hue <= 8 then
                        return 5;
                    else
                        if p.wide_hue <= 13 then
                            if p.fine_gb <= 14 then
                                if p.wide_hue <= 4 then
                                    return 6;
                                else
                                    if p.wide_y <= 68 then
                                        if p.texture <= 5 then
                                            if p.context_hue <= 9 then
                                                return 6;
                                            else
                                                return 8;
                                            end if;
                                        else
                                            return 8;
                                        end if;
                                    else
                                        return 6;
                                    end if;
                                end if;
                            else
                                if p.wide_rg <= 23 then
                                    if p.local_rg <= 23 then
                                        return 9;
                                    else
                                        return 6;
                                    end if;
                                else
                                    return 6;
                                end if;
                            end if;
                        else
                            return 6;
                        end if;
                    end if;
                end if;
            else
                if p.fine_y <= 125 then
                    if p.wide_rg <= 35 then
                        if p.scale_delta <= -4 then
                            return 6;
                        else
                            if p.context_y <= 121 then
                                return 6;
                            else
                                return 8;
                            end if;
                        end if;
                    else
                        return 6;
                    end if;
                else
                    if p.context_hue <= 21 then
                        return 6;
                    else
                        return 3;
                    end if;
                end if;
            end if;
        end if;
    end;

    function matte_slot(fine, broad, surround, wide, local : rgb8; light, texture : byte_value;
                        eye_code : natural) return matte_index is
        variable p : attributes;
    begin
        -- Evidence from the paired-eye stage overrides the generic grade.
        case eye_code is
            when 1 => return 10;
            when 2 => return 7;
            when 3 => return 4;
            when 4 => return 2;
            when 5 => return 24;
            when 6 => return 21;
            when 7 => return 18;
            when others => null;
        end case;
        p.fine_y := luma(fine);
        p.fine_rg := fine(0) - fine(1);
        p.fine_gb := fine(1) - fine(2);
        p.fine_rb := p.fine_rg + p.fine_gb;
        p.fine_hue := p.fine_rg - p.fine_gb;
        p.broad_y := luma(broad);
        p.broad_rg := broad(0) - broad(1);
        p.broad_gb := broad(1) - broad(2);
        p.broad_rb := p.broad_rg + p.broad_gb;
        p.broad_hue := p.broad_rg - p.broad_gb;
        p.context_y := luma(surround);
        p.context_rg := surround(0) - surround(1);
        p.context_gb := surround(1) - surround(2);
        p.context_rb := p.context_rg + p.context_gb;
        p.context_hue := p.context_rg - p.context_gb;
        p.wide_y := luma(wide);
        p.wide_rg := wide(0) - wide(1);
        p.wide_gb := wide(1) - wide(2);
        p.wide_rb := p.wide_rg + p.wide_gb;
        p.wide_hue := p.wide_rg - p.wide_gb;
        p.local_y := luma(local);
        p.local_rg := local(0) - local(1);
        p.local_gb := local(1) - local(2);
        p.local_rb := p.local_rg + p.local_gb;
        p.local_hue := p.local_rg - p.local_gb;
        p.detail := light - p.fine_y;
        p.scale_delta := p.fine_y - p.broad_y;
        p.texture := texture;
        if p.local_y <= 70 then
            if p.local_rg <= 7 then
                if p.local_y <= 36 then
                    return region_lll(p);
                else
                    return region_llh(p);
                end if;
            else
                if p.fine_y <= 57 then
                    return region_lhl(p);
                else
                    return region_lhh(p);
                end if;
            end if;
        else
            if p.broad_hue <= 2 then
                if p.broad_y <= 85 then
                    return region_hll(p);
                else
                    return region_hlh(p);
                end if;
            else
                if p.fine_rg <= 22 then
                    return region_hhl(p);
                else
                    return region_hhh(p);
                end if;
            end if;
        end if;
    end;
end package body;
