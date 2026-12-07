library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;
use work.feedback_profiles.all;

entity top_palette_feedback is
    generic (W : positive := 2048; H : positive := 1152; K : positive range 1 to 30 := 24;
             CARTOON : boolean := true; ORDERED : boolean := false;
             PROFILE : rgb_k_range(0 to 30) := PORTRAIT_LUT; RESIZE : boolean := false);
    port (clk,rst_n : in std_logic; src : in channel; ready : out std_logic;
          dst : out channel; sink : in std_logic;
          -- Monitor the exact bus transactions delivered to the clustering engine.
          write_slot : out natural; write_color : out std_logic_vector(23 downto 0);
          requested_bands : in natural range 0 to 30 := 0);
end;
architecture rtl of top_palette_feedback is
    type phase_t is (stream,drain,read_old,read_measure,calculate,read_population,read_error_low,read_error_high,
                     read_first,read_extreme,save_stats,decide,scan_pairs,merge_pair,stage);
    signal phase : phase_t;
    signal slot,representative : natural range 1 to K;
    type colors_t is array(1 to K) of rgb8;
    type populations_t is array(1 to K) of natural range 0 to W*H;
    type errors_t is array(1 to K) of unsigned(47 downto 0);
    signal next_colors, anchors, means, first_pixel, extreme : colors_t;
    signal populations : populations_t;
    signal errors : errors_t;
    signal enabled : std_logic_vector(1 to K);
    signal budget : natural range 0 to 30;
    signal scene_cut : boolean;
    signal i,j,best_i,best_j : natural range 1 to K;
    signal best_cost : unsigned(95 downto 0);
    signal old_color : rgb8;
    signal rd,wr : natural;
    signal lut_in : std_logic_vector(23 downto 0);
    signal lut_out : std_logic_vector(31 downto 0);
    signal src_gate : channel;
    signal allow : std_logic;
    function leader(j : positive) return positive is
    begin
        for i in 1 to K loop
            if i<=j and PROFILE(i)=PROFILE(j) then return i; end if;
        end loop;
        return j;
    end;
begin
    representative<=leader(slot);
    ready<=allow when phase=stream else '0';
    src_gate<=src when phase=stream else CHANNEL_ZERO;
    rd<=representative when phase=read_old else
        32+representative when phase=read_measure else
        64+representative when phase=read_population else
        96+representative when phase=read_error_low else
        128+representative when phase=read_error_high else
        160+representative when phase=read_first else
        192+representative when phase=read_extreme else 0;
    wr<=slot when phase=stage else 0;
    write_slot<=wr;
    lut_in<=pack(next_colors(representative)) when enabled(representative)='1' else pack(next_colors(1));
    write_color<=lut_in;
    quantizer : entity work.feedback_quantizer
        generic map (W => W, H => H, K => K, CARTOON => CARTOON,
                     ORDERED => ORDERED, PROFILE => PROFILE, RESIZE => RESIZE)
        port map (clk => clk, rst_n => rst_n, src => src_gate, ready => allow,
                  dst => dst, sink => sink, rd => rd, wr => wr,
                  centroid_lut_in => lut_in, centroid_lut_out => lut_out);
    process(clk)
        variable anchor,observed,updated : rgb8;
        variable delta,step : integer;
        variable used,goal,free_slot,split_slot,n : natural;
        variable max_error : unsigned(47 downto 0);
        variable product,cost : unsigned(95 downto 0);
        variable weighted : unsigned(39 downto 0);
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                phase<=stream;slot<=1;budget<=0;
                for b in 1 to K loop
                    anchors(b)<=entry_color(PROFILE,b);
                    if primary_slot(PROFILE,b) then enabled(b)<='1';else enabled(b)<='0';end if;
                end loop;
            else
                case phase is
                when stream =>
                    if src.valid='1' and ready='1' and src.sof='1' then budget<=requested_bands;end if;
                    if src.valid='1' and ready='1' and src.eof='1' then phase<=drain; end if;
                when drain =>
                    if dst.valid='1' and sink='1' and dst.eof='1' then
                        slot<=1;phase<=read_old;
                    end if;
                when read_old => phase<=read_measure;
                when read_measure =>
                    old_color<=unpack(lut_out(23 downto 0));phase<=calculate;
                when calculate =>
                    anchor:=anchors(representative);
                    observed:=unpack(lut_out(23 downto 0));updated:=old_color;
                    scene_cut<=lut_out(25)='1';
                    means(slot)<=observed;
                    if lut_out(25)='1' then
                        updated:=entry_color(PROFILE,slot);anchors(slot)<=updated;
                        if primary_slot(PROFILE,slot) then enabled(slot)<='1';end if;
                    elsif lut_out(24)='1' then
                        for ch in 0 to 2 loop
                            delta:=(observed(ch)+anchor(ch)+1)/2-old_color(ch);
                            if delta<0 then step:=-((-delta+4)/8);else step:=(delta+4)/8;end if;
                            updated(ch):=maximum(0,minimum(255,maximum(anchor(ch)-12,
                                minimum(anchor(ch)+12,old_color(ch)+step))));
                        end loop;
                    end if;
                    next_colors(slot)<=updated;
                    if RESIZE then phase<=read_population;
                    elsif slot<K then slot<=slot+1;phase<=read_old;
                    else slot<=1;phase<=stage;end if;
                when read_population => phase<=read_error_low;
                when read_error_low =>
                    populations(slot)<=to_integer(unsigned(lut_out));phase<=read_error_high;
                when read_error_high =>
                    errors(slot)(31 downto 0)<=unsigned(lut_out);phase<=read_first;
                when read_first =>
                    errors(slot)(47 downto 32)<=unsigned(lut_out(15 downto 0));phase<=read_extreme;
                when read_extreme =>
                    first_pixel(slot)<=unpack(lut_out(23 downto 0));phase<=save_stats;
                when save_stats =>
                    extreme(slot)<=unpack(lut_out(23 downto 0));
                    if slot<K then slot<=slot+1;phase<=read_old;
                    else slot<=1;phase<=decide;end if;
                when decide =>
                    used:=0;goal:=0;free_slot:=0;split_slot:=0;max_error:=(others=>'0');
                    for b in 1 to K loop
                        if primary_slot(PROFILE,b) then
                            goal:=goal+1;
                            if enabled(b)='1' then
                                used:=used+1;
                                if errors(b)>max_error and first_pixel(b)/=extreme(b) then
                                    max_error:=errors(b);split_slot:=b;
                                end if;
                            elsif free_slot=0 then free_slot:=b;end if;
                        end if;
                    end loop;
                    if budget>0 then goal:=minimum(goal,budget);end if;
                    phase<=stage;
                    if not scene_cut and used<goal and free_slot>0 and split_slot>0 then
                        next_colors(split_slot)<=first_pixel(split_slot);anchors(split_slot)<=first_pixel(split_slot);
                        next_colors(free_slot)<=extreme(split_slot);anchors(free_slot)<=extreme(split_slot);
                        enabled(free_slot)<='1';
                    elsif not scene_cut and used>goal and K>1 then
                        i<=1;j<=minimum(2,K);best_cost<=(others=>'1');phase<=scan_pairs;
                    end if;
                when scan_pairs =>
                    if enabled(i)='1' and enabled(j)='1' then
                        n:=populations(i)+populations(j);
                        cost:=(others=>'0');
                        if n>0 then
                            -- Fixed-point Ward cost with eight fractional bits.
                            product:=ieee.numeric_std.resize(to_unsigned(populations(i),32)*to_unsigned(populations(j),32)
                                     *to_unsigned(distance(means(i),means(j)),18),96);
                            cost:=shift_left(product,8)/n;
                        end if;
                        if cost<best_cost then best_cost<=cost;best_i<=i;best_j<=j;end if;
                    end if;
                    if j<K then j<=j+1;
                    elsif i<K-1 then i<=i+1;j<=i+2;
                    else phase<=merge_pair;end if;
                when merge_pair =>
                    n:=populations(best_i)+populations(best_j);
                    if n>0 then
                        for ch in 0 to 2 loop
                            weighted:=to_unsigned(populations(best_i),32)*to_unsigned(next_colors(best_i)(ch),8)
                                +to_unsigned(populations(best_j),32)*to_unsigned(next_colors(best_j)(ch),8);
                            updated(ch):=to_integer((weighted+n/2)/n);
                        end loop;
                        next_colors(best_i)<=updated;anchors(best_i)<=updated;
                    end if;
                    enabled(best_j)<='0'; phase<=stage;
                when stage =>
                    if slot=K then phase<=stream;
                    else slot<=slot+1;end if;
                end case;
            end if;
        end if;
    end process;
end;
