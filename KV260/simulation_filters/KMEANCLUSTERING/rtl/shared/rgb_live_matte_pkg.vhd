library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;

package rgb_live_matte_pkg is
    subtype byte_value is integer range 0 to 255;
    type rgb8 is array (0 to 2) of byte_value;
    subtype slot_t is integer range 1 to 30;
    type palette_t is array (slot_t) of rgb8;
    -- Six ordered skin bands, twelve neutral bands, six hue families with two
    -- levels each. Seeds give deterministic colour on the first camera frame.
    constant SEEDS : palette_t := (
        (99,70,54),(136,98,74),(158,114,85),(185,136,102),(211,156,118),(232,181,144),
        (29,29,29),(41,41,41),(54,54,54),(69,69,69),(87,87,87),(106,106,106),
        (125,125,125),(145,145,145),(165,165,165),(185,185,185),(208,208,208),(226,226,226),
        (126,64,58),(219,131,119),(138,121,60),(222,204,133),(65,117,62),(143,205,133),
        (56,113,119),(126,201,207),(62,72,130),(133,151,216),(116,63,123),(203,135,209));
    function unpack(word : std_logic_vector(23 downto 0)) return rgb8;
    function pack(c : rgb8) return std_logic_vector;
    function luma(c : rgb8) return byte_value;
    -- family 0 = skin, 1 = neutral, 2..7 = red, yellow, green, cyan, blue, magenta
    function family(c : rgb8) return natural;
    function grade(c : rgb8; f : natural) return rgb8;
    function training_slot(c : rgb8; f : natural) return slot_t;
end package;

package body rgb_live_matte_pkg is
    function clip(v : integer) return byte_value is
    begin
        return maximum(0, minimum(255,v));
    end;
    function unpack(word : std_logic_vector(23 downto 0)) return rgb8 is
    begin
        return (to_integer(unsigned(word(23 downto 16))),to_integer(unsigned(word(15 downto 8))),
                to_integer(unsigned(word(7 downto 0))));
    end;
    function pack(c : rgb8) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(c(0),8) & to_unsigned(c(1),8) & to_unsigned(c(2),8));
    end;
    function luma(c : rgb8) return byte_value is
    begin
        return (c(0)+2*c(1)+c(2))/4;
    end;
    function family(c : rgb8) return natural is
        variable rg,gb,spread,y : integer;
    begin
        rg := c(0)-c(1); gb := c(1)-c(2); y := luma(c);
        spread := maximum(c(0),maximum(c(1),c(2)))-minimum(c(0),minimum(c(1),c(2)));
        if rg >= maximum(7,y/6) and gb >= -2 and gb <= rg+4 and rg < 88 and y >= 35 then
            return 0;
        elsif spread <= maximum(20,y/4) then
            return 1;
        elsif c(0) = maximum(c(0),maximum(c(1),c(2))) then
            if 2*gb > rg then return 3; elsif -2*gb > c(0)-c(2) then return 7; end if;
            return 2;
        elsif c(1) = maximum(c(0),maximum(c(1),c(2))) then
            if 2*(c(0)-c(2)) > gb then return 3;
            elsif 2*(c(2)-c(0)) > -rg then return 5; end if;
            return 4;
        else
            if 2*rg > -gb then return 7; elsif -2*rg > c(2)-c(0) then return 5; end if;
            return 6;
        end if;
    end;
    function grade(c : rgb8; f : natural) return rgb8 is
        variable y,t,spread : integer;
        variable result : rgb8;
    begin
        y := luma(c);
        if f = 0 then
            -- Lift portrait midtones and roll the highlights into a broad band.
            if y < 85 then t := 2*y-9;
            elsif y < 112 then t := 161+(y-85)/8;
            else t := 164+3*(y-112)/4; end if;
            spread := maximum(18, minimum(53, (c(0)-c(2))*3/4+10));
            result := (clip(t+spread),clip(t-spread/6),clip(t-spread));
        elsif f = 1 then
            if y < 48 then t := y+5;
            elsif y < 108 then t := 53+(y-48)*5/2;
            else t := 203+(y-108)/8; end if;
            for k in 0 to 2 loop result(k) := clip(t+(c(k)-y)/4); end loop;
        else
            for k in 0 to 2 loop result(k) := clip(c(k)+minimum(y/2,(255-y)/2)); end loop;
        end if;
        return result;
    end;
    function training_slot(c : rgb8; f : natural) return slot_t is
        variable first,last : slot_t;
    begin
        if f = 0 then first := 1; last := 6;
        elsif f = 1 then first := 7; last := 18;
        else
            if luma(c) < 145 then return 19+2*(f-2); end if;
            return 20+2*(f-2);
        end if;
        for i in 1 to 17 loop
            if i >= first and i < last and 2*luma(c) < luma(SEEDS(i))+luma(SEEDS(i+1)) then return i; end if;
        end loop;
        return last;
    end;
end package body;
