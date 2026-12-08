library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_live_matte_pkg.all;

-- Scene-independent, single-pass 24-colour matte surface quantizer.
-- All history advances on accepted pixels only. No frame capture or eye/face
-- detection is needed; hue and brightness are derived from the camera stream.
entity axis_surface_global is
    generic (MAX_WIDTH : positive);
    port (clk, rst_n : in std_logic;
          src : in std_logic_vector(23 downto 0); valid : in std_logic; ready : out std_logic;
          sof, eol : in std_logic; dst : out std_logic_vector(23 downto 0);
          out_valid : out std_logic; sink : in std_logic; out_sof, out_eol : out std_logic);
end entity;

architecture rtl of axis_surface_global is
    subtype family_t is natural range 0 to 7;
    subtype index_t is natural range 0 to 23;
    type colors_t is array(index_t) of rgb8;
    -- Six warm/complexion and six neutral levels, two levels per chromatic
    -- family (red, yellow, green, cyan, blue, magenta). All are matte RGB888.
    constant PALETTE : colors_t := (
        (66,54,45),(117,86,64),(150,110,85),(177,127,98),(211,156,119),(228,172,139),
        (36,35,35),(60,60,61),(94,90,88),(138,137,139),(194,192,192),(234,233,231),
        (130,52,53),(225,124,121),
        (124,111,51),(227,210,134),
        (55,119,65),(147,207,143),
        (48,112,123),(133,205,210),
        (61,77,141),(138,157,222),
        (122,60,128),(203,137,211));
    type rgb_line_t is array(0 to MAX_WIDTH-1) of rgb8;
    type index_line_t is array(0 to MAX_WIDTH-1) of index_t;
    signal raw_above, smooth_above : rgb_line_t;
    signal slot_above : index_line_t;
    signal raw_left, smooth_left : rgb8;
    signal slot_left : index_t;
    signal x : natural range 0 to MAX_WIDTH-1;
    signal first_row : boolean;
    signal advance : std_logic;

    function abs_diff(a,b : byte_value) return natural is
    begin
        if a>=b then return a-b; else return b-a; end if;
    end function;

    function delta(a,b : rgb8) return natural is
        variable d, v : natural := 0;
    begin
        for c in 0 to 2 loop
            v := abs_diff(a(c),b(c));
            if v>d then d:=v; end if;
        end loop;
        return d;
    end function;

    function hue(c : rgb8) return family_t is
        variable r,g,b,hi,lo : integer;
    begin
        r:=c(0); g:=c(1); b:=c(2);
        hi:=r; lo:=r;
        if g>hi then hi:=g; end if;
        if b>hi then hi:=b; end if;
        if g<lo then lo:=g; end if;
        if b<lo then lo:=b; end if;
        if hi-lo <= 12+luma(c)/16 then return 1; end if;
        if r=hi then
            if g>=b and r-g<=88 and g-b<=r-g+12 then return 0;
            elsif 2*(g-b)>r-b then return 3;
            elsif 2*(b-g)>r-g then return 7;
            else return 2; end if;
        elsif g=hi then
            if 2*(r-b)>g-b then return 3;
            elsif 2*(b-r)>g-r then return 5;
            else return 4; end if;
        else
            if 2*(r-g)>b-g then return 7;
            elsif 2*(g-r)>b-r then return 5;
            else return 6; end if;
        end if;
    end function;

    function slot_family(i : index_t) return family_t is
    begin
        if i<6 then return 0;
        elsif i<12 then return 1;
        else return 2+(i-12)/2; end if;
    end function;

    function tone_error(c : rgb8; i : index_t) return natural is
    begin
        return abs_diff(luma(c),luma(PALETTE(i)));
    end function;
begin
    advance <= not out_valid or sink;
    ready <= rst_n and advance;
    process(clk)
        variable raw, c : rgb8;
        variable col : natural range 0 to MAX_WIDTH-1;
        variable top, left_ok, up_ok, left_flat, up_flat : boolean;
        variable f : family_t;
        variable winner : index_t;
        variable best, cost : natural;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                x<=0; first_row<=true;
                out_valid<='0'; out_sof<='0'; out_eol<='0';
                dst<=(others=>'0');
            elsif advance='1' then
                out_valid<=valid;
                if valid='1' then
                    raw:=unpack(src);
                    col:=x; top:=first_row;
                    if sof='1' then col:=0; top:=true; end if;
                    left_ok:=false; up_ok:=false;
                    left_flat:=false; up_flat:=false;
                    if col/=0 then
                        left_ok:=delta(raw,raw_left)<=24 and delta(raw,smooth_left)<=32;
                        left_flat:=delta(raw,raw_left)<=12;
                    end if;
                    if not top then
                        up_ok:=delta(raw,raw_above(col))<=24 and delta(raw,smooth_above(col))<=32;
                        up_flat:=delta(raw,raw_above(col))<=12;
                    end if;
                    -- Causal edge-aware 2-D smoothing. Neighbours across a
                    -- source contour never participate; use only valid history.
                    for ch in 0 to 2 loop
                        if left_ok and up_ok then
                            c(ch):=(2*raw(ch)+smooth_left(ch)+smooth_above(col)(ch)+2)/4;
                        elsif left_ok then
                            c(ch):=(raw(ch)+smooth_left(ch)+1)/2;
                        elsif up_ok then
                            c(ch):=(raw(ch)+smooth_above(col)(ch)+1)/2;
                        else c(ch):=raw(ch); end if;
                    end loop;
                    f:=hue(c);
                    -- Never let smoothing turn a clearly chromatic source
                    -- into a neutral or different hue family.
                    if hue(raw)/=1 and (not left_ok or not up_ok) then f:=hue(raw); end if;
                    winner:=0; best:=256;
                    for i in PALETTE'range loop
                        if slot_family(i)=f then
                            cost:=tone_error(c,i);
                            if cost<best then winner:=i; best:=cost; end if;
                        end if;
                    end loop;
                    -- Spatial hysteresis: reuse an adjacent label only in a
                    -- flat area, within the same hue and eight luma codes of
                    -- the optimum. Never propagate across a strong edge.
                    if up_ok and up_flat then
                        if slot_family(slot_above(col))=f then
                            if tone_error(c,slot_above(col))<=best+8 then winner:=slot_above(col); end if;
                        end if;
                    end if;
                    if left_ok and left_flat then
                        if slot_family(slot_left)=f then
                            if tone_error(c,slot_left)<=best+8 then winner:=slot_left; end if;
                        end if;
                    end if;
                    raw_above(col)<=raw; smooth_above(col)<=c; slot_above(col)<=winner;
                    raw_left<=raw; smooth_left<=c; slot_left<=winner;
                    dst<=pack(PALETTE(winner)); out_sof<=sof; out_eol<=eol;
                    if eol='1' then x<=0; first_row<=false;
                    else x<=col+1; first_row<=top; end if;
                end if;
            end if;
        end if;
    end process;
end architecture;
