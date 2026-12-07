library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

package feedback_profiles is
    -- RGB literals in the verified Filter 1 centroid slot order.
    constant PORTRAIT_LUT : rgb_k_range(0 to 30) := (
        1 => (210,166,139),
        2 => (43,43,45),
        3 => (190,186,182),
        4 => (90,88,80),
        5 => (223,220,212),
        6 => (186,142,115),
        7 => (128,127,110),
        8 => (152,151,149),
        9 => (157,114,96),
        10 => (101,84,77),
        11 => (67,64,65),
        12 => (139,109,92),
        13 => (224,221,213),
        14 => (216,171,143),
        15 => (104,104,91),
        16 => (80,74,66),
        17 => (134,105,89),
        18 => (193,189,185),
        19 => (45,55,72),
        20 => (215,212,205),
        21 => (92,75,68),
        22 => (104,88,80),
        23 => (100,75,67),
        24 => (46,45,46),
        others => (0,0,0));
    type q4 is array(0 to 2) of natural range 0 to 4080;
    function smooth(c : rgb8; history : q4; border : boolean) return q4;
    function rgb(history : q4) return rgb8;
    function distance(a,b : rgb8) return natural;
    function entry_color(t : rgb_k_range; j : positive) return rgb8;
    function primary_slot(t : rgb_k_range; j : positive) return boolean;
    function neutral_scene_grade(pixel : rgb8) return rgb8;
end package;
package body feedback_profiles is
    function entry_color(t : rgb_k_range; j : positive) return rgb8 is
    begin return (t(j).max,t(j).mid,t(j).min); end;
    function primary_slot(t : rgb_k_range; j : positive) return boolean is
    begin
        for i in 1 to t'high loop
            if i<j and t(i)=t(j) then return false; end if;
        end loop;
        return true;
    end;
    function smooth(c : rgb8; history : q4; border : boolean) return q4 is
        variable delta, weight : natural := 0;
        variable difference : integer range -255 to 255;
        variable result : q4;
    begin
        if border then
            return (16 * c(0), 16 * c(1), 16 * c(2));
        end if;
        for j in 0 to 2 loop
            difference := c(j) - (history(j) + 8) / 16;
            if difference < 0 then difference := -difference; end if;
            delta := maximum(delta, difference);
        end loop;
        if delta < 12 then weight := 1;
        elsif delta < 24 then weight := 2;
        elsif delta < 40 then weight := 4;
        elsif delta < 64 then weight := 8;
        else weight := 16;
        end if;
        for j in 0 to 2 loop
            result(j) := ((16 - weight) * history(j) + 16 * weight * c(j) + 8) / 16;
        end loop;
        return result;
    end function;

    function rgb(history : q4) return rgb8 is
    begin
        return ((history(0) + 8) / 16, (history(1) + 8) / 16, (history(2) + 8) / 16);
    end function;

    function distance(a, b : rgb8) return natural is
        variable dr, dg, db : integer range -255 to 255;
    begin
        dr := a(0) - b(0);
        dg := a(1) - b(1);
        db := a(2) - b(2);
        return dr * dr + dg * dg + db * db;
    end function;

    function neutral_scene_grade(pixel : rgb8) return rgb8 is
        variable c : rgb8 := pixel;
        variable color : rgb8;
        variable light, dominance, blend, shade, transition_weight, base_light : integer;
        variable skin_tone : rgb8;
        -- Six complexion anchors from the accepted portrait, ordered by lightness.
        type tones_t is array(0 to 5) of rgb8;
        constant complexion : tones_t := (
            (92,75,68),(104,88,80),(139,109,92),
            (157,114,96),(186,142,115),(216,171,143));
    begin
        light := luma(c);
        -- Relative red excess separates warm skin from bright, sandy
        -- neutrals. Use smoothed channels so noise does not flip hue.
        dominance := c(0)-c(1) - light/16 - maximum(0,c(1)-c(2))/4;
        blend := maximum(0,minimum(16,2*(dominance-3)));
        blend := minimum(blend,maximum(0,light-30));

        -- Progress through the six reference skin tones. A short
        -- transition around each threshold softens isolated steps.
        shade := maximum(0,minimum(4,(light-18)/18));
        transition_weight := maximum(0,minimum(16,2*(light-18-18*shade-5)));
        base_light := minimum(225,maximum(43,light + (240-light)/8));
        for ch in 0 to 2 loop
            skin_tone(ch) := ((16-transition_weight)*complexion(shade)(ch)
                           + transition_weight*complexion(shade+1)(ch)+8)/16;
            color(ch) := maximum(0,minimum(255,base_light+(c(ch)-light)/3));
            c(ch) := ((16-blend)*color(ch)+blend*skin_tone(ch)+8)/16;
        end loop;
        return c;
    end function;
end package body;
