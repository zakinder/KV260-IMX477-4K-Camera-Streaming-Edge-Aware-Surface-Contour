library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_live_matte_pkg.all;
use work.feedback_profiles.all;
use work.portrait_grade.all;
use work.surface_matte_grade.all;

entity axis_surface_portrait is
    generic (MAX_WIDTH : positive);
    port (clk, rst_n : in std_logic; width : in unsigned(15 downto 0);
          src : in std_logic_vector(23 downto 0); valid : in std_logic; ready : out std_logic;
          eye_lift : in natural range 0 to 7; sof, eol : in std_logic; dst : out std_logic_vector(23 downto 0);
          out_valid : out std_logic; sink : in std_logic; out_sof, out_eol : out std_logic);
end entity;

architecture rtl of axis_surface_portrait is
    type phase_t is (first_line, replay, stream);
    signal phase : phase_t;
    type sample_t is record
        pixel : rgb8;
        light : byte_value;
        coarse, context_rgb, wide, local : rgb8;
        texture : byte_value;
        eye : natural range 0 to 7;
    end record;
    type line_t is array (0 to MAX_WIDTH-1) of sample_t;
    type history_t is array (0 to MAX_WIDTH-1) of q4;
    type wide_q6 is array(0 to 2) of natural range 0 to 16320;
    type wide_line is array (0 to MAX_WIDTH-1) of wide_q6;
    type source_line is array (0 to MAX_WIDTH-1) of rgb8;
    signal first : line_t;
    signal x : natural range 0 to MAX_WIDTH-1;
    signal olive_count : natural range 0 to MAX_WIDTH;
    signal calibrated : boolean;
    signal graded : rgb8;
    signal style_index : matte_index;
    signal use_matte : boolean;
    type texture_history_t is array (0 to MAX_WIDTH-1) of mean_q4;
    signal gvalid, gsof, geol, advance : std_logic;
begin
    advance <= not out_valid or sink;
    ready <= rst_n and advance when phase /= replay else '0';

    process(clk)
        variable above, broad_rows : history_t;
        variable left, vertical, broad_left, broad_v : q4;
        variable broad : rgb8;
        variable context_rows : history_t;
        variable wide_rows : wide_line;
        variable wide_left, wide_above : wide_q6;
        variable source_above : source_line;
        variable source_left, input_rgb, upper_rgb : rgb8;
        variable texture_rows : texture_history_t;
        variable context_left, context_v : q4;
        variable texture_left, texture_v : mean_q4;
        variable hf : byte_value;
        variable c, anchor : rgb8;
        variable q : sample_t;
        variable hits : natural;
        variable d, best, winner : natural;
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                phase<=first_line; x<=0; olive_count<=0; calibrated<=false;
                gvalid<='0'; out_valid<='0'; out_sof<='0'; out_eol<='0';
            elsif advance='1' then
                out_valid<=gvalid;
                if gvalid='1' then
                    if use_matte then
                        dst<=pack(MATTE_PALETTE(style_index));
                    else
                        best:=natural'high; winner:=1;
                        for j in 1 to 24 loop
                            anchor:=entry_color(PORTRAIT_LUT,j);
                            d:=distance(graded,anchor);
                            if d<best then best:=d; winner:=j; end if;
                        end loop;
                        dst<=pack(entry_color(PORTRAIT_LUT,winner));
                    end if;
                    out_sof<=gsof; out_eol<=geol;
                end if;
                gvalid<='0';
                if phase=replay then
                    q:=first(x);
                    gsof<='1' when x=0 else '0';
                    geol<='1' when x+1=to_integer(width) else '0';
                    if x+1=to_integer(width) then x<=0; phase<=stream;
                    else x<=x+1; end if;
                elsif valid='1' then
                    input_rgb:=unpack(src); c:=input_rgb; q.light:=luma(c);
                    -- Short color estimate keeps fine strand and lip contrasts.
                    if x=0 then source_left:=c; end if;
                    if phase=first_line then upper_rgb:=c; else upper_rgb:=source_above(x); end if;
                    for ch in 0 to 2 loop
                        q.local(ch):=(2*c(ch)+source_left(ch)+upper_rgb(ch)+2)/4;
                    end loop;
                    source_above(x):=c; source_left:=c;
                    left:=smooth(c,left,x=0);
                    c:=rgb(left);
                    if phase=first_line then
                        for ch in 0 to 2 loop vertical(ch):=16*c(ch); end loop;
                        hits:=olive_count;
                        if c(1)-c(2)>15 and c(1)-c(2)>c(0)-c(1)+8 then hits:=hits+1; end if;
                        olive_count<=hits;
                        if eol='1' then calibrated<=hits>to_integer(width)/8; phase<=replay; end if;
                    else
                        vertical:=smooth(c,above(x),false);
                    end if;
                    above(x):=vertical;
                    q.pixel:=rgb(vertical); q.eye:=eye_lift;
                    -- A second edge-aware scale consolidates flat skin and fabric.
                    broad_left:=smooth(q.pixel,broad_left,x=0);
                    broad:=rgb(broad_left);
                    if phase=first_line then
                        for ch in 0 to 2 loop broad_v(ch):=16*broad(ch); end loop;
                    else broad_v:=smooth(broad,broad_rows(x),false); end if;
                    broad_rows(x):=broad_v; q.coarse:=rgb(broad_v);
                    -- Use local average contrast to distinguish textured beard
                    -- and fabric from equally dark, smooth walls and skin.
                    hf:=abs(q.light-luma(q.pixel));
                    texture_left:=update_mean(hf,texture_left,x=0);
                    texture_v:=update_mean((texture_left+8)/16,texture_rows(x),phase=first_line);
                    texture_rows(x):=texture_v;
                    q.texture:=(texture_v+8)/16;
                    for ch in 0 to 2 loop
                        context_left(ch):=update_mean(q.coarse(ch),context_left(ch),x=0);
                        context_v(ch):=update_mean((context_left(ch)+8)/16,context_rows(x)(ch),phase=first_line);
                    end loop;
                    context_rows(x):=context_v;
                    q.context_rgb:=rgb(context_v);
                    -- Wider illumination estimate uses two gain-1/64 integrators.
                    for ch in 0 to 2 loop
                        if x=0 then wide_left(ch):=64*q.coarse(ch);
                        else wide_left(ch):=(63*wide_left(ch)+64*q.coarse(ch)+32)/64; end if;
                        if phase=first_line then wide_above(ch):=64*((wide_left(ch)+32)/64);
                        else wide_above(ch):=(63*wide_rows(x)(ch)+64*((wide_left(ch)+32)/64)+32)/64; end if;
                        q.wide(ch):=(wide_above(ch)+32)/64;
                    end loop;
                    wide_rows(x):=wide_above;
                    if phase=first_line then first(x)<=q; end if;
                    gsof<=sof; geol<=eol;
                    if eol='1' then x<=0; else x<=x+1; end if;
                end if;
                if phase=replay or (phase=stream and valid='1') then
                    use_matte<=not calibrated;
                    if calibrated then
                        graded<=grade_pixel(q.pixel,q.light);
                    else
                        style_index<=matte_slot(q.pixel,q.coarse,q.context_rgb,q.wide,q.local,q.light,q.texture,q.eye);
                    end if;
                    gvalid<='1';
                end if;
            end if;
        end if;
    end process;
end architecture;
