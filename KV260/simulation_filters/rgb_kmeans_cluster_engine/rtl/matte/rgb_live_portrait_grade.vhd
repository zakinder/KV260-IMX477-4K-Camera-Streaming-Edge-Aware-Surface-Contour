library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;
use work.rgb_live_neutral_pkg.all;
use work.rgb_live_portrait_table.all;

-- Filter 27 portrait context adapted to the balanced live stream. The 5x5
-- and 3x3 windows end at the arriving pixel for zero look-ahead at EOF.
entity rgb_live_portrait_grade is
    generic (WIDTH : positive);
    port (clk, rst_n : in std_logic;
          base : in channel; raw : in rgb8;
          result : out channel; aligned_raw : out rgb8; result_family : out natural range 0 to 7;
          aligned_context : out light_context := NO_CONTEXT);
end entity;

architecture rtl of rgb_live_portrait_grade is
    type sideband is record
        p : channel; raw : rgb8;
    end record;
    type history4 is array (0 to 3) of rgb8;
    type row_store is array (0 to WIDTH-1) of history4;
    signal rows : row_store;
    type sum_rgb is array (0 to 2) of natural range 0 to 1275;
    type last_columns is array (0 to 3) of sum_rgb;
    signal columns : last_columns;
    signal s1 : sideband;
    signal fine,held,held_medium : rgb8;
    type fixed_rgb is array (0 to 2) of integer range 0 to 16320;
    type group_row is array (0 to (WIDTH-1)/8) of fixed_rgb;
    signal vertical, medium_row : group_row;
    signal horizontal, medium_horizontal : fixed_rgb;
    type features_t is array (0 to 17) of integer range -255 to 255;
    type stage_t is record
        side : sideband; features : features_t; node : natural range 0 to TREE'high;
    end record;
    type pipeline_t is array (0 to 6) of stage_t;
    signal pipe : pipeline_t;
    type two_colors is array (0 to 1) of rgb8;
    type vote_rows is array (0 to WIDTH-1) of two_colors;
    type vote_cols is array (0 to 2) of two_colors;
    signal vote_line : vote_rows;
    signal vote_left : vote_cols;
    type window_t is array (0 to 8) of rgb8;
    signal vote_window : window_t;
    signal vote_side : sideband;
    signal vote_context : light_context;
    signal full_window : boolean;
    function step(n : natural; f : features_t) return natural is
    begin
        if f(TREE(n).feature)<=TREE(n).cut then return TREE(n).lo; end if;
        return TREE(n).hi;
    end;
    function portrait_family(c : rgb8) return natural is
        variable rg,gb : integer;
    begin
        rg:=c(0)-c(1); gb:=c(1)-c(2);
        if rg>=8 and gb>=1 and gb<=rg+10 and rg+gb>=21 and rg<=95 then return 0; end if;
        return family(c);
    end;
begin
    process(clk)
        variable h : history4; variable sum : sum_rgb; variable col : last_columns;
        variable x,y,total,group_x,vstep,hstep : integer;
        variable broad,medium : rgb8; variable hq,vq,mh,mv : fixed_rgb;
        variable win : window_t; variable value,chosen : rgb8;
        variable votes : natural range 0 to 9;
        variable p : channel; variable f : features_t;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                s1.p<=CHANNEL_ZERO;
                for i in pipe'range loop pipe(i).side.p<=CHANNEL_ZERO; end loop;
                vote_side.p<=CHANNEL_ZERO; result<=CHANNEL_ZERO; result_family<=1;
            else
                s1 <= (base,raw);
                if base.valid='1' then
                    x:=base.xcnt; y:=base.ycnt; h:=rows(x);
                    rows(x)<=(raw,h(0),h(1),h(2)); col:=columns;
                    for k in 0 to 2 loop
                        total:=raw(k);
                        for d in 0 to 3 loop
                            if y=0 then total:=total+raw(k);
                            else total:=total+h(minimum(y-1,d))(k); end if;
                        end loop;
                        sum(k):=total;
                        for d in 0 to 3 loop
                            if x=0 then total:=total+sum(k);
                            else total:=total+col(minimum(x-1,d))(k); end if;
                        end loop;
                        fine(k)<=(total+12)/25;
                    end loop;
                    columns <= (sum,col(0),col(1),col(2));
                end if;

                if s1.p.valid='1' then
                    broad:=held; medium:=held_medium; group_x:=s1.p.xcnt/8;
                    if s1.p.xcnt mod 8=0 then
                        for k in 0 to 2 loop
                            if group_x=0 then hq(k):=fine(k)*64;
                            else
                                hstep:=(fine(k)*64-horizontal(k)+16+16384)/32-512;
                                hq(k):=horizontal(k)+hstep;
                            end if;
                            if s1.p.ycnt=0 then vq(k):=hq(k);
                            else
                                vstep:=(hq(k)-vertical(group_x)(k)+128+16384)/256-64;
                                vq(k):=vertical(group_x)(k)+vstep;
                            end if;
                            broad(k):=(vq(k)+32)/64;
                            -- Intermediate context spans about 32 columns by 16 rows.
                            if group_x=0 then mh(k):=fine(k)*64;
                            else mh(k):=medium_horizontal(k)+(fine(k)*64-medium_horizontal(k)+2+16384)/4-4096;
                            end if;
                            if s1.p.ycnt=0 then mv(k):=mh(k);
                            else mv(k):=medium_row(group_x)(k)+(mh(k)-medium_row(group_x)(k)+8+16384)/16-1024;
                            end if;
                            medium(k):=(mv(k)+32)/64;
                        end loop;
                        horizontal<=hq; vertical(group_x)<=vq; held<=broad;
                        medium_horizontal<=mh; medium_row(group_x)<=mv; held_medium<=medium;
                    end if;
                    f:=(fine(0),fine(1),fine(2),fine(0)-fine(1),fine(1)-fine(2),luma(fine),
                        broad(0),broad(1),broad(2),broad(0)-broad(1),broad(1)-broad(2),
                        luma(fine)-luma(broad),luma(s1.raw)-luma(fine), medium(0),medium(1),medium(2),
                        medium(0)-medium(1),medium(1)-medium(2));
                    pipe(0).features<=f;
                end if;
                -- s1 and its features enter the tree on the same edge.
                pipe(0).side<=s1; pipe(0).node<=0;
                for i in 1 to pipe'high loop
                    pipe(i).side<=pipe(i-1).side;
                    if pipe(i-1).side.p.valid='1' then
                        pipe(i).features<=pipe(i-1).features;
                        pipe(i).node<=step(step(pipe(i-1).node,pipe(i-1).features),pipe(i-1).features);
                    end if;
                end loop;

                vote_side<=pipe(pipe'high).side;
                if pipe(pipe'high).side.p.valid='1' then
                    f:=pipe(pipe'high).features;
                    vote_context <= (f(5), (f(13)+2*f(14)+f(15))/4, (f(6)+2*f(7)+f(8))/4,
                                     f(16), f(9), f(10));
                    x:=pipe(pipe'high).side.p.xcnt;
                    value:=unpack(std_logic_vector(to_unsigned(TREE(pipe(pipe'high).node).color,24)));
                    win(8):=value; win(5):=vote_line(x)(0); win(2):=vote_line(x)(1);
                    for row in 0 to 2 loop
                        win(3*row):=vote_left(row)(1); win(3*row+1):=vote_left(row)(0);
                        vote_left(row)<=(win(3*row+2),win(3*row+1));
                    end loop;
                    vote_line(x)<=(value,win(5)); vote_window<=win;
                    full_window<=x>=2 and pipe(pipe'high).side.p.ycnt>=2;
                end if;
                p:=vote_side.p; result_family<=1; aligned_raw<=vote_side.raw; aligned_context<=vote_context;
                if p.valid='1' then
                    chosen:=vote_window(8);
                    -- A strict majority must occur among the first five taps.
                    if full_window then
                        for i in 0 to 4 loop
                            votes:=0;
                            for j in 0 to 8 loop
                                if vote_window(j)=vote_window(i) then votes:=votes+1; end if;
                            end loop;
                            if votes>=5 and abs(vote_window(i)(0)-vote_window(8)(0))<=64
                                and abs(vote_window(i)(1)-vote_window(8)(1))<=64
                                and abs(vote_window(i)(2)-vote_window(8)(2))<=64 then chosen:=vote_window(i); end if;
                        end loop;
                    end if;
                    p.red:=std_logic_vector(to_unsigned(4*chosen(0),10));
                    p.green:=std_logic_vector(to_unsigned(4*chosen(1),10));
                    p.blue:=std_logic_vector(to_unsigned(4*chosen(2),10));
                    result_family<=portrait_family(chosen);
                end if;
                result<=p;
            end if;
        end if;
    end process;
end architecture;
