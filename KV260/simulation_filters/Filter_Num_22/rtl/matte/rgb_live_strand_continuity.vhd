library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;
use work.rgb_live_neutral_pkg.all;

-- A muted bright fibre may lean two pixels between rows. Describe each completed
-- row using transverse ridges; match these to the present pixel without looking
-- ahead in the incoming video or feeding enhanced pixels back into the detector.
entity rgb_live_strand_continuity is
    generic (WIDTH : positive; CONFIRM_NEUTRALS : boolean := false);
    port (clk, rst_n : in std_logic; base : in channel; raw_rgb : in rgb8;
          base_family : in natural range 0 to 7;
          styled : out channel; style_family : out natural range 0 to 7;
          evidence : in neutral_cue := NO_CUE);
end entity;

architecture rtl of rgb_live_strand_continuity is
    type ridge_t is record
        peak, flank : byte_value;
    end record;
    type ridge_array is array (natural range <>) of ridge_t;
    type descriptor is record
        ridges : ridge_array(0 to 2);
        dense_rows : std_logic_vector(5 downto 0);
        hits : natural range 0 to 32;
    end record;
    type line_t is array (0 to WIDTH-1) of descriptor;
    signal line : line_t;
    signal prior, pending : descriptor;
    signal write_valid : boolean;
    signal write_x : natural range 0 to WIDTH-1;
    type color_history is array (1 to 8) of rgb8;
    type density_delay is array (1 to 19) of std_logic_vector(5 downto 0);
    signal raw_history : color_history;
    signal ridge_history : ridge_array(1 to 17);
    signal densities : density_delay;
    signal seeds, starts : std_logic_vector(31 downto 0);
    signal hit_count, run_count : natural range 0 to 32;

    signal p0,p1,p2 : channel;
    signal raw0,raw1,raw2 : rgb8;
    signal family0,family1,family2 : natural range 0 to 7;
    signal track1 : integer range -510 to 255;
    signal dense_support1, repeated1 : boolean;
    signal cue0, cue1 : neutral_cue;
    signal confirmed2 : optional_luma;
    signal context1, weight2 : natural range 0 to 16;
    signal y2,base_y2,gain2, strand_y2 : byte_value;
    signal use_strand_y2 : boolean;

    type tone_sample is record
        camera_y, matte_y : byte_value;
        family_id : natural range 0 to 7;
    end record;
    type tone_line is array (0 to WIDTH-1) of tone_sample;
    signal tones : tone_line;
    signal above : tone_sample;
    signal strand_pixel : channel;
    signal strand_family : natural range 0 to 7;
    signal camera_y : byte_value;

    function weight(v : integer) return natural is
    begin
        return maximum(0,minimum(16,v));
    end;
    function bit_count(b : std_logic) return natural is
    begin
        if b='1' then return 1; end if;
        return 0;
    end;
begin
    process(clk)
        variable center : rgb8;
        variable ridge : ridge_t;
        variable y, rg, gb, best, votes, hits, runs, query_y, lift, ridge_gain, strand_y : integer;
        variable seed, edge_start, dense : std_logic;
        variable estimate, delta : integer;
        variable fiber, neutral : boolean;
        variable field : light_context;
        variable color : rgb8;
        variable packed : std_logic_vector(23 downto 0);
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                p0 <= CHANNEL_ZERO; p1 <= CHANNEL_ZERO; p2 <= CHANNEL_ZERO;
                strand_pixel <= CHANNEL_ZERO; strand_family <= 0;
                seeds <= (others=>'0'); starts <= (others=>'0');
                hit_count <= 0; run_count <= 0; write_valid <= false;
            else
                if write_valid then line(write_x) <= pending; end if;
                write_valid <= false;
                p0 <= base;
                if base.valid='1' then
                    prior <= line(base.xcnt);
                    cue0 <= evidence;
                    raw0 <= raw_rgb; family0 <= base_family;
                end if;
                p1 <= p0; cue1 <= cue0; family1 <= family0; raw1 <= raw0;
                if p0.valid='1' then
                    y := luma(raw0);
                    center := raw_history(4);
                    ridge.peak := luma(center);
                    ridge.flank := maximum(luma(raw_history(8)),y);
                    rg := center(0)-center(1); gb := center(1)-center(2);
                    seed := '0';
                    if ridge.peak>=ridge.flank+5 and rg>=4 and rg<=24 and
                       gb>=2 and gb<=14 and ridge.peak>=45 and ridge.peak<=112 then seed := '1'; end if;
                    edge_start := seed and not seeds(0);
                    hits := hit_count + bit_count(seed) - bit_count(seeds(31));
                    runs := run_count + bit_count(edge_start) - bit_count(starts(31));
                    hit_count <= hits; run_count <= runs;
                    seeds <= seeds(30 downto 0) & seed; starts <= starts(30 downto 0) & edge_start;
                    dense := '0';
                    if hits>=3 and runs>=2 then dense := '1'; end if;

                    raw_history <= raw0 & raw_history(1 to 7);
                    ridge_history <= ridge & ridge_history(1 to 16);
                    densities <= prior.dense_rows & densities(1 to 18);
                    -- The newest seed is centred at x-4. Its 32-wide strip
                    -- spans x-35..x-4, centred at the write address x-19.
                    if p0.xcnt>=40 then
                        pending.ridges <= (ridge_history(17),ridge_history(15),ridge_history(13));
                        pending.hits <= hits;
                        pending.dense_rows <= densities(19)(4 downto 0) & dense;
                        write_x <= p0.xcnt-19; write_valid <= true;
                    end if;

                    -- min(peak,current)-flank penalizes jumping into a dark gap.
                    best := -255;
                    for j in prior.ridges'range loop
                        best := maximum(best,minimum(prior.ridges(j).peak,y)-prior.ridges(j).flank);
                    end loop;
                    track1 <= best;
                    votes := 0;
                    for j in prior.dense_rows'range loop votes := votes+bit_count(prior.dense_rows(j)); end loop;
                    dense_support1 <= votes > 0;
                    repeated1 <= votes >= 2;
                    context1 <= weight(minimum((votes-1)*6,(prior.hits+1)*3));
                end if;
                p2 <= p1; family2 <= family1; raw2 <= raw1;
                if p1.valid='1' then
                    y := luma(raw1); rg := raw1(0)-raw1(1); gb := raw1(1)-raw1(2);
                    query_y := luma(unpack(p1.red(9 downto 2)&p1.green(9 downto 2)&p1.blue(9 downto 2)));
                    y2 <= y; base_y2 <= query_y;
                    gain2 <= maximum(0,minimum(184,2*y+maximum(-8,minimum(20,track1))+20)-query_y);
                    weight2 <= 0;
                    if p1.xcnt>=21 and p1.xcnt<WIDTH-19 and p1.ycnt>=6 and family1<=1 and
                       rg>=2 and rg<=26 and gb>=1 and gb<=16 and y>=38 and y<=108 then
                        weight2 <= weight(minimum(context1,minimum(2*(track1+8),4*(y/6+3-rg))));
                    end if;
                    -- A confirmed low-chroma crest can extend past a dense patch.
                    -- Follow its measured height, with a lower ceiling than the
                    -- broad texture lift so adjacent fibres retain separation.
                    ridge_gain := minimum(172,2*y+minimum(16,track1))-query_y;
                    if p1.xcnt>=21 and p1.xcnt<WIDTH-19 and p1.ycnt>=6 and family1<=1 and
                       dense_support1 and track1>=2 and rg>=1 and rg<=12 and gb>=0 and
                       gb<=14 and y>=42 and y<=125 and ridge_gain>=8 then
                        gain2 <= ridge_gain;
                        weight2 <= 16;
                    end if;
                    -- Guide a supported silver fibre from its measured luminance.
                    -- Neutral crests may roll down from an over-bright grade;
                    -- on warm surfaces require a corroborated low-chroma ridge.
                    strand_y := y + y/2 + maximum(0,minimum(16,track1)) + 32;
                    if family1=0 then strand_y := strand_y + 8; end if;
                    strand_y := minimum(180,strand_y);
                    strand_y2 <= strand_y;
                    use_strand_y2 <= p1.xcnt>=21 and p1.xcnt<WIDTH-19 and p1.ycnt>=6 and
                        rg>=1 and rg<=12 and gb>=0 and gb<=16 and y>=42 and y<=125 and
                        ((family1=1 and dense_support1 and track1>=2 and strand_y>=query_y-24) or
                         (family1=0 and rg<=gb and track1>=-4 and (dense_support1 or track1>=4)
                          and strand_y>=query_y+8));
                    if CONFIRM_NEUTRALS then
                        -- The grade and family are still original at this point.
                        -- First test the aligned ridge. Its two flanks were both
                        -- seen in the completed prior row, even at full throughput.
                        field := cue1.field;
                        estimate := cue1.prediction + regional_offset(field,dense_support1);
                        if dense_support1 and track1>=2 and field.broad_rg>=6 and
                           field.broad_y>=field.medium_y+8 and field.medium_rg<=14 and rg<=15 then
                            estimate := estimate+maximum(0,minimum(24,y-field.medium_y+track1));
                        end if;
                        fiber := p1.xcnt>=21 and p1.xcnt<WIDTH-19 and p1.ycnt>=6 and
                                 family1<=1 and y>=36 and y<=128 and rg>=-3 and rg<=22 and gb>=-3 and gb<=18 and
                                 (dense_support1 or track1>=2 or
                                  (y>=field.medium_y+3 and cue1.supported_patch and field.broad_rg>=5));
                        neutral := family1=1 or
                            (estimate>=cue1.grade_y+12 and rg<=13 and gb<=13 and (track1>=2 or repeated1)) or
                            (estimate>=cue1.grade_y+8 and rg<=16 and gb<=16 and field.broad_rg>=5 and
                             (track1>=2 or dense_support1 or y>=field.medium_y+6));
                        confirmed2 <= cue1.eye_y;
                        if cue1.eye_y<0 and fiber and neutral then
                            delta := maximum(-35,minimum(74,estimate-cue1.grade_y));
                            confirmed2 <= maximum(0,minimum(224,cue1.grade_y+delta));
                        end if;
                    end if;
                end if;

                strand_pixel <= p2; strand_family <= family2; camera_y <= y2;
                lift := (weight2*gain2)/16;
                if p2.valid='1' and ((CONFIRM_NEUTRALS and confirmed2>=0) or
                   (not CONFIRM_NEUTRALS and (lift>=8 or use_strand_y2))) then
                    strand_y := base_y2+lift;
                    if use_strand_y2 then strand_y := strand_y2; end if;
                    if CONFIRM_NEUTRALS then strand_y := confirmed2; end if;
                    for k in color'range loop
                        color(k) := maximum(0,minimum(255,strand_y+(raw2(k)-y2)/4));
                    end loop;
                    packed := pack(color);
                    strand_pixel.red <= packed(23 downto 16)&"00"; strand_pixel.green <= packed(15 downto 8)&"00";
                    strand_pixel.blue <= packed(7 downto 0)&"00"; strand_family <= 1;
                end if;
            end if;
        end if;
    end process;
    -- Filter the query before quantization. Keep the active palette unchanged
    -- and stop the recurrence at family boundaries or a strong luminance edge.
    tone_continuity : process(clk)
        variable color : rgb8;
        variable current_y, filtered_y : byte_value;
        variable sample : tone_sample;
        variable packed : std_logic_vector(23 downto 0);
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                styled <= CHANNEL_ZERO;
                style_family <= 0;
            else
                styled <= strand_pixel;
                style_family <= strand_family;
                if strand_pixel.valid='1' then
                    color := unpack(strand_pixel.red(9 downto 2) & strand_pixel.green(9 downto 2) &
                                    strand_pixel.blue(9 downto 2));
                    current_y := luma(color);
                    filtered_y := current_y;
                    if strand_pixel.ycnt>0 and above.family_id=strand_family and
                       camera_y+12>=above.camera_y and camera_y<=above.camera_y+12 and
                       current_y+72>=above.matte_y and current_y<=above.matte_y+72 then
                        filtered_y := (3*above.matte_y + current_y + 2)/4;
                    end if;
                    sample := (camera_y, filtered_y, strand_family);
                    tones(strand_pixel.xcnt) <= sample;
                    for k in color'range loop
                        color(k) := maximum(0, minimum(255, color(k)+filtered_y-current_y));
                    end loop;
                    packed := pack(color);
                    styled.red <= packed(23 downto 16) & "00";
                    styled.green <= packed(15 downto 8) & "00";
                    styled.blue <= packed(7 downto 0) & "00";
                end if;

                -- Prefetch the preceding row for the pixel entering this stage.
                -- Forward the new value on a same-address read (one-column raster).
                if p2.valid='1' then
                    if strand_pixel.valid='1' and strand_pixel.xcnt=p2.xcnt then
                        above <= sample;
                    else
                        above <= tones(p2.xcnt);
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture;
