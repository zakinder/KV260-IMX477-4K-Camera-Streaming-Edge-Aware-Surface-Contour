-- Bounded look-ahead for single-portrait eye detail. Tile averages are
-- collected with the RGB raster. Local contrast at two scales finds small
-- neutral patches; only a sufficiently coherent, paired response can lift
-- the delayed source pixel. All input and output state follows AXI transfers.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_live_matte_pkg.all;

entity axis_portrait_eye_detail is
    generic (MAX_WIDTH, MAX_HEIGHT : positive);
    port (clk,rst_n : in std_logic; width,height : in unsigned(15 downto 0);
          src : in std_logic_vector(23 downto 0); valid : in std_logic; ready : out std_logic;
          dst : out std_logic_vector(23 downto 0); lift : out natural range 0 to 7;
          out_valid : out std_logic; sink : in std_logic; out_sof,out_eol : out std_logic);
end entity;

architecture rtl of axis_portrait_eye_detail is
    function tile_size(w : positive) return positive is
    begin
        if w>=1440 then return 8; elsif w>=720 then return 4; else return 2; end if;
    end;
    constant T : positive := tile_size(MAX_WIDTH);
    constant COLS : positive := (MAX_WIDTH+T-1)/T;
    -- 6 tile rows for coarse context, 1 for voting, 10 for pairing,
    -- and 3 for the upper edge of an eye aperture.
    constant DELAY : positive := 20;
    constant BANKS : positive := DELAY+1;
    constant LINES : positive := minimum(MAX_HEIGHT,BANKS*T);
    type pixel_memory is array(0 to LINES*MAX_WIDTH-1) of std_logic_vector(23 downto 0);
    type descriptor is record y : byte_value; rb,gb : integer range -255 to 255; end record;
    type descriptors is array(0 to BANKS*COLS-1) of descriptor;
    type masks is array(0 to BANKS*COLS-1) of boolean;
    type sums_t is array(0 to COLS-1,0 to 2) of natural range 0 to 255*T*T;
    type seed_t is record
        col : natural range 0 to COLS-1; row : natural range 0 to (MAX_HEIGHT-1)/T; light,dark : byte_value; chroma : integer range -255 to 255;
        iris_side : integer range -1 to 1;
        score : natural range 0 to 543; valid : boolean;
    end record;
    constant EMPTY : seed_t := (0,0,0,0,0,0,0,false);
    type seeds_t is array(0 to 31) of seed_t;
    type state_t is (capture,shape,vote,search,emit);
    signal state : state_t;
    signal ix,ox : natural range 0 to MAX_WIDTH-1;
    signal iy,oy : natural range 0 to MAX_HEIGHT-1;
    signal full_band : natural range 0 to (MAX_HEIGHT-1)/T;
    signal col : natural range 0 to COLS-1;
    signal finished : boolean;
    signal look : natural range 0 to 31;
    signal insert_pos : natural range 0 to 31;
    signal recent : seeds_t;
    signal target,eye_a,eye_b : seed_t;
    signal best_pair : natural range 0 to 1086;
    signal last_read : boolean;
    signal read_a,read_b : seed_t;
    signal data_q : std_logic_vector(23 downto 0);
    signal sx,sy : natural;
    function idx(y,x : natural) return natural is
    begin return (y mod BANKS)*COLS+x; end;
    -- Codes 1..4 shade the sclera, 5..6 shade the iris/lid, 7 marks a catchlight.
    function eye_tone(c : rgb8; x,y : natural; s : seed_t; tilt : integer) return natural is
        variable dx,dy,side_x,iris_x,delta,chroma,falloff : integer;
        variable secondary : boolean;
    begin
        if not s.valid then return 0; end if;
        dx:=integer(x)-integer(s.col*T+T/2);
        if abs(dx)>14*T then return 0; end if;
        dy:=integer(y)-integer(s.row*T+T/2) + T/2 - dx*tilt/8;
        if abs(dy)>3*T then return 0; end if;
        iris_x:=dx-s.iris_side*5*T;
        delta:=luma(c)-s.dark;
        if abs(iris_x)<=3*T and abs(dy)<=3*T then
            if iris_x*iris_x+dy*dy<=8*T*T then
                if delta<=5 then return 5; end if;
                if delta<=11 then return 6; end if;
                -- Small source highlights inside the iris stay distinct from
                -- the wider, brighter sclera on either side.
                if iris_x*iris_x+dy*dy <= 4*T*T and delta >= 19
                   and abs(c(0)-c(2)) <= 15 then return 7; end if;
            end if;
        end if;
        -- Both sides of the iris must have supporting source contrast.
        secondary:=abs(dx-s.iris_side*10*T)<abs(dx);
        if secondary then side_x:=dx-s.iris_side*10*T; else side_x:=dx; end if;
        if abs(side_x)>7*T/2 or abs(dy)>5*T/2 then return 0; end if;
        chroma:=c(0)-c(2);
        if chroma>minimum(30,s.chroma+11) or abs(c(1)-c(2))>12 then return 0; end if;
        falloff:=maximum(0,abs(side_x)-T)/3+maximum(0,abs(dy)-T);
        -- Retain the illumination difference between the lit and shaded eyes.
        delta:=delta-falloff-maximum(0,chroma-s.chroma)
                     + maximum(-4,minimum(4,(integer(s.light)-58)/2));
        if secondary then delta:=delta-3; end if;
        if delta<maximum(7,(s.light-s.dark)/4) then return 0; end if;
        if delta<(s.light-s.dark)*2/3 then return 1; end if;
        if delta<s.light-s.dark-4 then return 2; end if;
        if delta>s.light-s.dark+5 then return 4; end if;
        return 3;
    end;
    signal tilt_q,read_tilt : integer range -2 to 2;
begin
    ready<=rst_n when state=capture else '0';
    dst<=data_q;
    lift<=maximum(eye_tone(unpack(data_q),sx,sy,read_a,read_tilt),
                  eye_tone(unpack(data_q),sx,sy,read_b,read_tilt)) when out_valid='1' else 0;
    process(clk)
        variable pixels : pixel_memory;
        variable grid : descriptors;
        variable mask : masks;
        variable sums : sums_t;
        variable v,avg : rgb8;
        variable total,cell,tiles,yy,kx,ky,n,score,gap,slope : integer;
        variable p,l,r,u,b,skin1,skin2 : descriptor;
        variable hit : boolean;
        variable candidate,peer : seed_t;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                state<=capture; ix<=0; iy<=0; ox<=0; oy<=0; col<=0;
                out_valid<='0'; data_q<=(others=>'0'); sx<=0; sy<=0;
                out_sof<='0'; out_eol<='0'; finished<=false; last_read<=false; tilt_q<=0;
                recent<=(others=>EMPTY); eye_a<=EMPTY; eye_b<=EMPTY; best_pair<=0; insert_pos<=0;
            else
                tiles:=(to_integer(width)+T-1)/T;
                if out_valid='1' and sink='1' then out_valid<='0'; end if;
                case state is
                when capture =>
                    if valid='1' then
                        pixels((iy mod LINES)*MAX_WIDTH+ix):=src;
                        v:=unpack(src); cell:=ix/T;
                        for ch in 0 to 2 loop
                            if ix mod T=0 and iy mod T=0 then total:=v(ch);
                            else total:=sums(cell,ch)+v(ch); end if;
                            sums(cell,ch):=total; avg(ch):=total/(T*T);
                        end loop;
                        if (ix mod T=T-1 or ix+1=to_integer(width)) and
                           (iy mod T=T-1 or iy+1=to_integer(height)) then
                            grid(idx(iy/T,cell)):=(luma(avg),avg(0)-avg(2),avg(1)-avg(2));
                        end if;
                        if ix+1=to_integer(width) then
                            ix<=0;
                            if iy mod T=T-1 or iy+1=to_integer(height) then
                                full_band<=iy/T; col<=0; state<=shape;
                            end if;
                            if iy+1=to_integer(height) then finished<=true;
                            else iy<=iy+1; end if;
                        else ix<=ix+1; end if;
                    end if;
                when shape =>
                    yy:=full_band-6; hit:=false;
                    if yy>=0 then
                        for scale in 1 to 2 loop
                            kx:=3*scale; ky:=2*scale;
                            -- Only complete tiles enter the detector.
                            if col>=kx and col+kx<to_integer(width)/T and yy>=ky and
                               yy+3*scale<to_integer(height)/T then
                                p:=grid(idx(yy,col)); l:=grid(idx(yy,col-kx)); r:=grid(idx(yy,col+kx));
                                u:=grid(idx(yy-ky,col)); b:=grid(idx(yy+ky,col));
                                skin1:=grid(idx(yy+3*scale,col-scale));
                                skin2:=grid(idx(yy+3*scale,col+scale));
                                if p.y>=32 and p.y<=120 and abs(p.rb)<=23 and abs(p.gb)<=9
                                  and p.y-minimum(l.y,r.y)>=14 and p.y-maximum(l.y,r.y)>=3
                                  and p.y-u.y>=6 and p.y-b.y>=2
                                  and maximum(skin1.rb,skin2.rb)>=maximum(12,p.rb+3) then hit:=true; end if;
                            end if;
                        end loop;
                        mask(idx(yy,col)):=hit;
                    end if;
                    if col+1=tiles then col<=0; state<=vote; else col<=col+1; end if;
                when vote =>
                    yy:=full_band-7; n:=0; candidate:=EMPTY;
                    if yy>=1 and col>=4 and col+4<tiles then
                        if mask(idx(yy,col)) then
                            for j in -1 to 1 loop
                                for i in -1 to 1 loop
                                    if mask(idx(yy+j,col+i)) then n:=n+1; end if;
                                end loop;
                            end loop;
                        end if;
                        if n>=5 then
                            p:=grid(idx(yy,col)); l:=grid(idx(yy,col-3)); r:=grid(idx(yy,col+3));
                            candidate:=(col,yy,p.y,minimum(l.y,r.y),p.rb,0,
                                        32*n+maximum(0,p.y-minimum(l.y,r.y)),true);
                            if l.y+grid(idx(yy,col-4)).y<=r.y+grid(idx(yy,col+4)).y then
                                candidate.iris_side:=-1;
                            else candidate.iris_side:=1; end if;
                        end if;
                    end if;
                    if candidate.valid then target<=candidate; look<=0; state<=search;
                    elsif col+1<tiles then col<=col+1;
                    elsif finished or full_band>=DELAY then state<=emit;
                    else state<=capture; end if;
                when search =>
                    peer:=recent(look);
                    gap:=abs(integer(target.col)-integer(peer.col));
                    score:=target.score+peer.score;
                    if peer.valid and gap>=22 and gap<=65 and
                       target.row-peer.row<=minimum(10,gap/4) and
                       abs(target.light-peer.light)<=30 and score>best_pair then
                        eye_a<=peer; eye_b<=target; best_pair<=score;
                        -- Rounded slope in eighths using comparisons only.
                        slope:=16*(integer(target.row)-integer(peer.row));
                        if slope>=3*gap then slope:=2;
                        elsif slope>=gap then slope:=1; else slope:=0; end if;
                        if target.col<peer.col then tilt_q<=-slope; else tilt_q<=slope; end if;
                    end if;
                    if look<31 then look<=look+1;
                    else
                        recent(insert_pos)<=target; insert_pos<=(insert_pos+1) mod 32;
                        if col+1<tiles then col<=col+1; state<=vote;
                        elsif finished or full_band>=DELAY then state<=emit;
                        else state<=capture; end if;
                    end if;
                when emit =>
                    if (out_valid='0' or sink='1') and not last_read then
                        read_a<=eye_a; read_b<=eye_b; read_tilt<=tilt_q;
                        data_q<=pixels((oy mod LINES)*MAX_WIDTH+ox); sx<=ox; sy<=oy;
                        out_valid<='1'; out_sof<='1' when ox=0 and oy=0 else '0';
                        out_eol<='1' when ox+1=to_integer(width) else '0';
                        if ox+1=to_integer(width) then
                            ox<=0;
                            if oy+1=to_integer(height) then last_read<=true;
                            else
                                oy<=oy+1;
                                if oy mod T=T-1 and not finished then state<=capture; end if;
                            end if;
                        else ox<=ox+1; end if;
                    end if;
                end case;
            end if;
        end if;
    end process;
end architecture;
