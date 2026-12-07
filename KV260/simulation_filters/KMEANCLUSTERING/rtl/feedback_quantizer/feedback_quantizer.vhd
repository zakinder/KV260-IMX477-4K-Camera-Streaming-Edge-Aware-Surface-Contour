library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;
use work.feedback_profiles.all;
use work.portrait_grade.all;

entity feedback_quantizer is
    generic (W,H,K : positive; CARTOON, ORDERED : boolean; PROFILE : rgb_k_range(0 to 30); RESIZE : boolean);
    port (clk,rst_n : in std_logic; src : in channel; ready : out std_logic;
          dst : out channel; sink : in std_logic; rd,wr : in natural;
          centroid_lut_in : in std_logic_vector(23 downto 0);
          centroid_lut_out : out std_logic_vector(31 downto 0));
end;
architecture rtl of feedback_quantizer is
    type sums_t is array (1 to K,0 to 2) of unsigned(39 downto 0);
    type counts_t is array (1 to K) of natural range 0 to W*H;
    type colors_t is array (1 to K) of rgb8;
    type order_t is array(0 to 2) of natural range 0 to 2;
    type row_t is array(0 to W-1) of q4;
    type energy_t is array(1 to K) of unsigned(47 downto 0);
    type residual_t is array(1 to K) of natural range 0 to 195075;
    signal energy : energy_t;
    signal widest : residual_t;
    signal first_pixel, extreme : colors_t;
    signal counts : counts_t;
    signal sums : sums_t;
    signal active,shadow : colors_t;
    signal written : std_logic_vector(1 to K);
    signal outliers : natural range 0 to W*H;
    signal held : channel;
begin
    assert K<=30 severity failure;
    check_profile : for j in 1 to K generate
        assert PROFILE(j).max<=255 and PROFILE(j).mid<=255 and PROFILE(j).min<=255
            report "Profile entries must fit three unsigned bytes" severity failure;
        assert not ORDERED or (PROFILE(j).max>=PROFILE(j).mid and PROFILE(j).mid>=PROFILE(j).min)
            report "Ordered profile must supply descending max/mid/min triples" severity failure;
    end generate;
    dst <= held;
    ready <= rst_n and (not held.valid or sink);
    process(clk)
        variable c,measurement,result_color,avg : rgb8;
        variable idx,tmp,best,d : natural;
        variable lane : order_t;
        variable banks : colors_t;
        variable horizontal,vertical : q4;
        variable rows : row_t;
        variable light : natural;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                held<=CHANNEL_ZERO; written<=(others=>'0'); outliers<=0;
                counts<=(others=>0); sums<=(others=>(others=>(others=>'0')));
                for j in 1 to K loop active(j)<=entry_color(PROFILE,j); end loop;
                centroid_lut_out<=(others=>'0');
            else
                -- Registered read, with separate windows for active colors and measured means.
                centroid_lut_out <= (others=>'0');
                if rd>=1 and rd<=K then
                    centroid_lut_out<=x"00" & pack(active(rd));
                elsif rd>32 and rd<=32+K then
                    idx:=rd-32;
                    if counts(idx)>0 then
                        for ch in 0 to 2 loop
                            avg(ch):=to_integer((sums(idx,ch)+counts(idx)/2)/counts(idx));
                        end loop;
                        centroid_lut_out<=x"00" & pack(avg);
                        if counts(idx)>=maximum(1,W*H/65536) then centroid_lut_out(24)<='1';end if;
                    end if;
                    if outliers>W*H/2 then centroid_lut_out(25)<='1'; end if;
                elsif RESIZE and rd>64 and rd<=64+K then
                    centroid_lut_out<=std_logic_vector(to_unsigned(counts(rd-64),32));
                elsif RESIZE and rd>96 and rd<=96+K then
                    centroid_lut_out<=std_logic_vector(energy(rd-96)(31 downto 0));
                elsif RESIZE and rd>128 and rd<=128+K then
                    centroid_lut_out(15 downto 0)<=std_logic_vector(energy(rd-128)(47 downto 32));
                elsif RESIZE and rd>160 and rd<=160+K then
                    centroid_lut_out<=x"00"&pack(first_pixel(rd-160));
                elsif RESIZE and rd>192 and rd<=192+K then
                    centroid_lut_out<=x"00"&pack(extreme(rd-192));
                end if;
                if wr>=1 and wr<=K then
                    shadow(wr)<=unpack(centroid_lut_in); written(wr)<='1';
                end if;
                if ready='1' then
                    held.valid<='0';
                    if src.valid='1' then
                        banks:=active;
                        if src.sof='1' then
                            if (and written)='1' then
                                banks:=shadow; active<=shadow; written<=(others=>'0');
                            end if;
                            counts<=(others=>0); sums<=(others=>(others=>(others=>'0'))); outliers<=0;
                        end if;
                        c:=unpack(src.red(9 downto 2)&src.green(9 downto 2)&src.blue(9 downto 2));
                        if CARTOON then
                            light:=luma(c);
                            horizontal:=smooth(c,horizontal,src.xcnt=0);
                            c:=rgb(horizontal);
                            if src.ycnt=0 then vertical:=(16*c(0),16*c(1),16*c(2));
                            else vertical:=smooth(c,rows(src.xcnt),false); end if;
                            rows(src.xcnt):=vertical;
                            c:=grade_pixel(rgb(vertical),light);
                        end if;
                        lane:=(0,1,2);
                        if ORDERED then
                            -- Stable descending order; equal channels retain RGB priority.
                            for a in 0 to 1 loop
                                for b in 0 to 1-a loop
                                    if c(lane(b))<c(lane(b+1)) then
                                        tmp:=lane(b); lane(b):=lane(b+1); lane(b+1):=tmp;
                                    end if;
                                end loop;
                            end loop;
                        end if;
                        for ch in 0 to 2 loop measurement(ch):=c(lane(ch)); end loop;
                        best:=195076;idx:=1;
                        for j in 1 to K loop
                            if primary_slot(PROFILE,j) then
                                d:=distance(measurement,banks(j));
                                if d<best then best:=d;idx:=j;end if;
                            end if;
                        end loop;
                        for ch in 0 to 2 loop
                            result_color(lane(ch)):=banks(idx)(ch);
                            if src.sof='1' then sums(idx,ch)<=to_unsigned(measurement(ch),40);
                            else sums(idx,ch)<=sums(idx,ch)+measurement(ch);end if;
                        end loop;
                        if src.sof='1' then counts(idx)<=1;else counts(idx)<=counts(idx)+1;end if;
                        if RESIZE then
                            if src.sof='1' then
                                energy<=(others=>(others=>'0'));
                                widest<=(others=>0);
                                first_pixel<=(others=>(others=>0));
                                extreme<=(others=>(others=>0));
                            end if;
                            if src.sof='1' or counts(idx)=0 then
                                energy(idx)<=to_unsigned(best,48);widest(idx)<=0;
                                first_pixel(idx)<=measurement;extreme(idx)<=measurement;
                            else
                                energy(idx)<=energy(idx)+best;
                                d:=distance(first_pixel(idx),measurement);
                                if d>widest(idx) then widest(idx)<=d;extreme(idx)<=measurement;end if;
                            end if;
                        end if;
                        if best>48*48 then
                            if src.sof='1' then outliers<=1;else outliers<=outliers+1;end if;
                        end if;
                        held<=src;
                        held.red<=std_logic_vector(to_unsigned(4*result_color(0),10));
                        held.green<=std_logic_vector(to_unsigned(4*result_color(1),10));
                        held.blue<=std_logic_vector(to_unsigned(4*result_color(2),10));
                    end if;
                end if;
            end if;
        end if;
    end process;
end;
