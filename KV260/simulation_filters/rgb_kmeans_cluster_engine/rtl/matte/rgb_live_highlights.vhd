library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;
use work.rgb_live_neutral_pkg.all;

-- Recover locally supported light detail for the classifier. raw_rgb is the
-- balanced sample before recursive smoothing; base is the same pixel after
-- smoothing and grading. Both advance on base.valid.
entity rgb_live_highlights is
    generic (WIDTH : positive; LIGHT_NEUTRALS : boolean := false);
    port (
        clk, rst_n   : in std_logic;
        base         : in channel;
        raw_rgb      : in rgb8;
        base_family  : in natural range 0 to 7;
        styled       : out channel;
        style_family : out natural range 0 to 7;
        field        : in light_context := NO_CONTEXT
    );
end entity;

architecture rtl of rgb_live_highlights is
    subtype weight is integer range 0 to 16;
    type sample_t is record
        pixel : channel;
        field : light_context;
        raw : rgb8;
        y : byte_value;
        family_id : natural range 0 to 7;
    end record;
    type row_word is array (1 to 4) of byte_value;
    type row_memory is array (0 to WIDTH-1) of row_word;
    type row_taps is array (1 to 10) of byte_value;
    signal rows : row_memory;
    signal past : row_word;
    signal west, upper_west : row_taps;
    signal s0, s1, s2 : sample_t;
    signal floor_y, span, support, turn : byte_value;
    signal eye_mix, strand_mix : weight;
    signal eye_gain, strand_gain, base_y : byte_value;

    signal northwest : byte_value;
    signal neighbors_agree : boolean;
    signal proposed, aligned_cue : neutral_cue;
    signal highlighted : channel;
    signal highlighted_family : natural range 0 to 7;
    signal aligned_raw : rgb8;

    function limit_weight(value : integer) return weight is
    begin
        return maximum(0,minimum(16,value));
    end;

    -- Positive when b is a peak or valley relative to both outer samples.
    function reversal(a,b,c : byte_value) return integer is
    begin
        return maximum(minimum(a-b,c-b),minimum(b-a,b-c));
    end;
begin
    process(clk)
        variable y, upper, low_y, high_y, base_luma : byte_value;
        variable relief, rg, gb, chroma, w, lift : integer;
        variable color : rgb8;
        variable west_close, north_close, diagonal_close : boolean;
        variable cue : neutral_cue;
        variable packed : std_logic_vector(23 downto 0);
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                s0.pixel <= CHANNEL_ZERO;
                s1.pixel <= CHANNEL_ZERO;
                s2.pixel <= CHANNEL_ZERO;
                highlighted <= CHANNEL_ZERO;
                highlighted_family <= 0;
            else
                s0.pixel <= base;
                if base.valid='1' then
                    s0.field <= field;
                    s0.y <= luma(raw_rgb);
                    s0.raw <= raw_rgb;
                    s0.family_id <= base_family;
                    past <= rows(base.xcnt);
                end if;

                s1 <= s0;
                if s0.pixel.valid='1' then
                    y := s0.y;
                    upper := past(4);
                    northwest <= past(1);
                    west_close := abs(y-west(1)) <= 6;
                    north_close := abs(y-past(1)) <= 6;
                    diagonal_close := abs(y-northwest) <= 6;
                    neighbors_agree <= (west_close and north_close) or
                                       (diagonal_close and (west_close or north_close));
                    -- Write the preceding accepted address on this port. Four
                    -- complete raster passes replace all unwritten history.
                    rows(s0.pixel.xcnt) <= y & past(1 to 3);
                    west <= y & west(1 to 9);
                    upper_west <= upper & upper_west(1 to 9);
                    low_y := minimum(minimum(west(4),west(10)),upper);
                    floor_y <= minimum(low_y,minimum(upper_west(5),upper_west(10)));
                    high_y := maximum(maximum(west(4),west(10)),upper);
                    span <= maximum(high_y,maximum(upper_west(5),upper_west(10))) -
                            minimum(low_y,minimum(upper_west(5),upper_west(10)));
                    support <= minimum(y,maximum(west(1),past(1)));
                    turn <= maximum(0,maximum(reversal(y,west(4),west(10)),
                                              reversal(upper,upper_west(5),upper_west(10))));
                end if;

                s2 <= s1;
                if s1.pixel.valid='1' then
                    y := s1.y;
                    relief := maximum(0,support-floor_y);
                    rg := s1.raw(0)-s1.raw(1);
                    gb := s1.raw(1)-s1.raw(2);
                    chroma := maximum(s1.raw(0),maximum(s1.raw(1),s1.raw(2))) -
                              minimum(s1.raw(0),minimum(s1.raw(1),s1.raw(2)));
                    -- Low-chroma crescent against a dark rim. support requires
                    -- at least one immediate neighbour to corroborate the peak.
                    w := minimum(2*(relief-11),2*(48-floor_y));
                    w := minimum(w,minimum(2*(y-38),2*(96-y)));
                    eye_mix <= limit_weight(minimum(w,minimum(2*(22-rg),3*(10-gb))));

                    -- A strand also needs a reversal across a row. A lone
                    -- monotonic edge does not meet this texture test.
                    w := minimum(3*(relief-3),3*(turn-1));
                    w := minimum(w,minimum(60-span,4*(rg-2)));
                    w := minimum(w,minimum(4*gb,2*(80-floor_y)));
                    w := minimum(w,minimum(2*(104-y),2*(25-rg)));
                    strand_mix <= limit_weight(minimum(w,2*(38-chroma)));

                    base_luma := luma(unpack(s1.pixel.red(9 downto 2) & s1.pixel.green(9 downto 2) &
                                            s1.pixel.blue(9 downto 2)));
                    if LIGHT_NEUTRALS then
                        cue := NO_CUE;
                        cue.field := s1.field;
                        cue.grade_y := base_luma;
                        cue.prediction := (3*y + 4*s1.field.fine_y + 11*base_luma + s1.field.medium_y + 120)/16;
                        if s1.pixel.xcnt>=10 and s1.pixel.ycnt>=4 and neighbors_agree then
                            cue.supported_patch := relief>=8;
                            if s1.family_id<=1 and y>=38 and y<=112 and rg>=-5 and rg<=20 and
                               gb>=-4 and gb<=15 and floor_y<=52 and relief>=7 and s1.field.medium_y<=40 and
                               ((base_luma<=87 and relief>13 and
                                 ((gb<=3 and s1.field.medium_rg>0) or (gb>3 and rg>5))) or
                                (base_luma>87 and gb<=3 and (base_luma>100 or relief>12))) then
                                cue.eye_y := minimum(182,2*support+34);
                            end if;
                        end if;
                        proposed <= cue;
                    end if;
                    base_y <= base_luma;
                    eye_gain <= maximum(0,minimum(170,2*support+minimum(32,relief))-base_luma);
                    strand_gain <= maximum(0,minimum(185,2*y+minimum(24,relief)+10)-base_luma);
                end if;

                aligned_raw <= s2.raw;
                aligned_cue <= proposed;
                highlighted <= s2.pixel;
                highlighted_family <= s2.family_id;
                if not LIGHT_NEUTRALS and s2.pixel.valid='1' and s2.pixel.xcnt>=10 and s2.pixel.ycnt>=4 then
                    lift := maximum(eye_mix*eye_gain,strand_mix*strand_gain)/16;
                    rg := s2.raw(0)-s2.raw(1);
                    if s2.y>=44 and ((s2.family_id=1 and lift>=8) or
                       (s2.family_id=0 and lift>=24 and rg<=s2.y/6+6)) then
                        for k in color'range loop
                            color(k) := minimum(255,maximum(0,base_y+lift+(s2.raw(k)-s2.y)/4));
                        end loop;
                        packed := pack(color);
                        highlighted.red <= packed(23 downto 16) & "00";
                        highlighted.green <= packed(15 downto 8) & "00";
                        highlighted.blue <= packed(7 downto 0) & "00";
                        highlighted_family <= 1;
                    end if;
                end if;
            end if;
        end if;
    end process;
    strands : entity work.rgb_live_strand_continuity
        generic map (WIDTH => WIDTH, CONFIRM_NEUTRALS => LIGHT_NEUTRALS)
        port map (clk => clk, rst_n => rst_n, base => highlighted, raw_rgb => aligned_raw,
                  base_family => highlighted_family, evidence => aligned_cue, styled => styled, style_family => style_family);
end architecture;
