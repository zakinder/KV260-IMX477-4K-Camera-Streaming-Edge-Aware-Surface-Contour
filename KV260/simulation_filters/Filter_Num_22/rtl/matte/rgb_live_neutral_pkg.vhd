library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

-- Statistics are measured on the balanced camera stream, before palette lookup.
package rgb_live_neutral_pkg is
    subtype color_difference is integer range -255 to 255;
    subtype optional_luma is integer range -1 to 255;
    type light_context is record
        fine_y, medium_y, broad_y : byte_value;
        medium_rg, broad_rg, broad_gb : color_difference;
    end record;
    constant NO_CONTEXT : light_context := (0,0,0,0,0,0);
    type neutral_cue is record
        field : light_context;
        eye_y : optional_luma;
        supported_patch : boolean;
        grade_y : byte_value;
        prediction : natural range 0 to 312;
    end record;
    constant NO_CUE : neutral_cue := (NO_CONTEXT,-1,false,0,0);
    function regional_offset(c : light_context; dense : boolean) return integer;
end package;

package body rgb_live_neutral_pkg is
    -- Signed display-code residual for shaded surfaces. Calibration used the
    -- same local and surrounding camera statistics for all training captures.
    function regional_offset(c : light_context; dense : boolean) return integer is
    begin
        if c.broad_y <= 76 then
            if c.broad_gb <= 5 then return -10; end if;
            if c.medium_y > 70 then return -8; end if;
            if c.broad_y <= 61 then
                if c.medium_y <= 36 then return 29; end if;
                return 4;
            end if;
            if c.medium_y <= 39 then return -14; end if;
            return -1;
        end if;
        if c.broad_gb > 10 then return -2; end if;
        if dense then
            if c.medium_y <= 45 then return -9; end if;
            return 23;
        end if;
        if c.broad_gb <= 7 then return -15; end if;
        if c.medium_y <= 46 then return -12; end if;
        return 7;
    end;
end package body;
