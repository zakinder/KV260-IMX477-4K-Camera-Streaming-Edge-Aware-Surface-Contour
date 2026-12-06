library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

-- Direct-bank mode of the clustering engine. Restrict nearest-centroid search
-- to the pixel's colour family; capture candidate RGBs with each pixel so a
-- bank swap cannot recolour the last pixels still in the distance pipeline.
entity rgb_live_cluster is
    port (clk, rst_n : in std_logic; source : in channel;
          color_family : in natural range 0 to 7;
          centroid_lut_in : in std_logic_vector(23 downto 0);
          k_ind_w, k_ind_r : in natural;
          centroid_lut_out : out std_logic_vector(31 downto 0); result : out channel; winner : out slot_t := 1);
end entity;
architecture rtl of rgb_live_cluster is
    signal active, staging, complete : palette_t;
    signal ready : boolean;
    type match_t is record color : rgb8; slot : slot_t; distance : natural range 0 to 3*255*255; end record;
    type matches_t is array (natural range <>) of match_t;
    type colors_t is array (0 to 11) of rgb8;
    type slots_t is array (0 to 11) of slot_t;
    signal candidate_slots : slots_t;
    signal candidates : colors_t;
    signal scored : matches_t(0 to 11);
    signal groups : matches_t(0 to 3);
    signal query : rgb8;
    signal p0,p1,p2 : channel;
    function nearer(a,b : match_t) return match_t is
    begin
        if b.distance<a.distance then return b; end if;
        return a;
    end;
begin
    process(clk)
        variable table_now : palette_t;
        variable first,last : slot_t;
        variable d,delta : integer;
        variable best : match_t;
        variable word : std_logic_vector(23 downto 0);
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                active <= SEEDS; staging <= SEEDS; ready <= false; winner <= 1;
                p0 <= CHANNEL_ZERO; p1 <= CHANNEL_ZERO; p2 <= CHANNEL_ZERO; result <= CHANNEL_ZERO;
                centroid_lut_out <= (others=>'0');
            else
                table_now := active;
                if source.valid='1' and source.sof='1' and ready then
                    table_now := complete; active <= complete; ready <= false;
                end if;
                if k_ind_w>=31 and k_ind_w<=60 then
                    staging(61-k_ind_w) <= unpack(centroid_lut_in);
                    if k_ind_w=31 then
                        complete <= staging; complete(30) <= unpack(centroid_lut_in); ready <= true;
                    end if;
                end if;
                centroid_lut_out <= (others=>'0');
                if k_ind_r>=31 and k_ind_r<=60 then
                    centroid_lut_out <= x"00" & pack(table_now(61-k_ind_r));
                end if;
                p0 <= source; p1 <= p0; p2 <= p1; result <= p2;
                if source.valid='1' then
                    query <= unpack(source.red(9 downto 2) & source.green(9 downto 2) & source.blue(9 downto 2));
                    if color_family=0 then first:=1; last:=6;
                    elsif color_family=1 then first:=7; last:=18;
                    else first:=19+2*(color_family-2); last:=first+1; end if;
                    for j in candidates'range loop
                        candidate_slots(j) <= minimum(first+j,last);
                        candidates(j) <= table_now(minimum(first+j,last));
                    end loop;
                end if;
                if p0.valid='1' then
                    for j in candidates'range loop
                        d:=0;
                        for k in 0 to 2 loop
                            delta:=query(k)-candidates(j)(k);
                            d:=d+delta*delta;
                        end loop;
                        scored(j) <= (candidates(j),candidate_slots(j),d);
                    end loop;
                end if;
                if p1.valid='1' then
                    for j in groups'range loop
                        groups(j) <= nearer(nearer(scored(3*j),scored(3*j+1)),scored(3*j+2));
                    end loop;
                end if;
                if p2.valid='1' then
                    best:=nearer(nearer(groups(0),groups(1)),nearer(groups(2),groups(3)));
                    word:=pack(best.color); winner <= best.slot;
                    result.red <= word(23 downto 16) & "00"; result.green <= word(15 downto 8) & "00";
                    result.blue <= word(7 downto 0) & "00";
                end if;
            end if;
        end if;
    end process;
end architecture;
