library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

-- Reuse the smoother's two causal taps. Recovered pixels never seed another
-- recovery. Only original camera samples vote on the next frame's settings.
entity rgb_live_skin_confidence is
    generic (WIDTH, HEIGHT : positive);
    port (clk, rst_n : in std_logic;
          pixel : in channel;
          raw_rgb, center, west, north : in rgb8;
          west_valid, north_valid : in boolean;
          base_family : in natural range 0 to 7;
          resolved_family : out natural range 0 to 7);
end entity;

architecture rtl of rgb_live_skin_confidence is
    constant MAX_COUNT : positive := (WIDTH*HEIGHT+15)/16;
    constant MIN_SUPPORT : positive := maximum(4, MAX_COUNT/1024);
    subtype count_t is natural range 0 to MAX_COUNT;
    signal skin_count, yellow_count, bright_count, pale_count : count_t;
    signal phase : natural range 0 to 15;
    signal recover_yellow, recover_pale : boolean;
    function warm(c : rgb8; core : boolean) return boolean is
        variable y,rg,gb : integer;
    begin
        y := luma(c); rg := c(0)-c(1); gb := c(1)-c(2);
        if y<38 or y>160 or rg>50 or gb<4 or gb>50 then return false; end if;
        if core then return rg>=maximum(7,y/9) and gb<=2*rg+4; end if;
        return rg>=maximum(6,y/10) and gb<=2*rg+6;
    end;
    function pale(c : rgb8; core : boolean) return boolean is
        variable y,rg,gb : integer;
    begin
        y := luma(c); rg := c(0)-c(1); gb := c(1)-c(2);
        if y<88 or y>186 or rg>40 or gb<4 then return false; end if;
        if core then return rg>=maximum(10,y/9) and gb<=rg+4; end if;
        return rg>=maximum(9,y/10) and gb<=rg+6;
    end;
    function compatible(a,b : rgb8) return boolean is
    begin
        for k in 0 to 2 loop
            if abs(a(k)-b(k))>10 then return false; end if;
        end loop;
        return true;
    end;
begin
    process(all)
        variable left_ok, upper_ok : boolean;
    begin
        resolved_family <= base_family;
        left_ok := west_valid and compatible(center,west);
        upper_ok := north_valid and compatible(center,north);
        if recover_yellow and base_family=3 and warm(center,false) then
            if (left_ok and warm(west,true)) or (upper_ok and warm(north,true)) then
                resolved_family <= 0;
            end if;
        elsif recover_pale and base_family=1 and pale(center,false) then
            if (left_ok and pale(west,true)) or (upper_ok and pale(north,true)) then
                resolved_family <= 0;
            end if;
        end if;
    end process;

    process(clk)
        variable skins, yellows, brights, pales : count_t;
        variable f : natural range 0 to 7;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                skin_count<=0; yellow_count<=0; bright_count<=0; pale_count<=0;
                phase<=0; recover_yellow<=false; recover_pale<=false;
            elsif pixel.valid='1' then
                skins:=skin_count; yellows:=yellow_count; brights:=bright_count; pales:=pale_count;
                if phase=0 then
                    f:=family(raw_rgb);
                    if f=0 then
                        skins:=skins+1;
                        if luma(raw_rgb)>=150 then brights:=brights+1; end if;
                    elsif f=3 and warm(raw_rgb,false) then yellows:=yellows+1;
                    elsif f=1 and pale(raw_rgb,false) then pales:=pales+1;
                    end if;
                end if;
                if pixel.eof='1' then
                    -- Evidence is normalized to the reliable skin population.
                    recover_yellow <= skins>=MIN_SUPPORT and yellows>=MIN_SUPPORT and yellows>skins/3;
                    recover_pale <= skins>=MIN_SUPPORT and brights>skins/128 and pales>=MIN_SUPPORT and pales>skins/32;
                    skin_count<=0; yellow_count<=0; bright_count<=0; pale_count<=0; phase<=0;
                else
                    skin_count<=skins; yellow_count<=yellows; bright_count<=brights; pale_count<=pales;
                    phase<=(phase+1) mod 16;
                end if;
            end if;
        end if;
    end process;
end architecture;
