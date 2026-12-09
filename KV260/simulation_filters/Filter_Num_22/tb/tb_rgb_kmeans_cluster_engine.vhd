library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
use work.rgb_cluster_pkg.all;

entity tb_rgb_kmeans_cluster_engine is
    generic (
        G_WIDTH        : positive := 2048;
        G_HEIGHT       : positive := 1152;
        G_INPUT_FILE   : string   := "input.rgb";
        G_OUTPUT_FILE  : string   := "output.rgb";
        G_PALETTE_FILE : string   := "palette.hex";
        G_REFERENCE_FILE : string := "corrected.rgb";
        G_FRAMES         : positive := 6;
        G_PREPROCESSED_INPUT : boolean := false;
        G_LIVE_MATTE     : boolean := false;
        G_TEST_GAPS      : boolean := false;
        G_PACKED_FRAMES  : boolean := false;
        G_SAVE_IMAGE_BALANCE : boolean := true;
        G_BALANCE_OUTPUT_FILE : string := "image_balance.rgb";
        G_PRESERVE_CAMERA_GAIN : integer range 0 to 1 := 0;
        G_MATTE_SIX : boolean := false;
        G_MATTE_REFERENCE_FILE : string := "matte.rgb";
        G_EYE_WHITES : boolean := false;
        G_EYE_CURVES : boolean := false;
        G_EYE_GLINTS : boolean := false;
        G_SURFACE_GRADE : integer range 0 to 3 := 0;
        G_FEEDBACK_MATTE : boolean := false
    );
end entity;

architecture sim of tb_rgb_kmeans_cluster_engine is
    constant LIVE_ENABLED : boolean := G_LIVE_MATTE or G_FEEDBACK_MATTE;
    constant FRAME_PIXELS : positive := G_WIDTH * G_HEIGHT;
    -- DPC and the bilateral passes drain rows after input EOF. On small
    -- images the tile-map solver also needs time to finish its divisions.
    constant FRAME_DRAIN : positive := 12 * G_WIDTH + 8192;
    constant CENTROIDS    : positive := 30;
    constant IDLE_ADDRESS : natural := 255;
    subtype word24 is std_logic_vector(23 downto 0);
    type palette_words is array (1 to CENTROIDS) of word24;
    type byte_file is file of character;
    type rgb8 is record
        r, g, b : natural range 0 to 255;
    end record;
    type palette_colors is array (1 to CENTROIDS) of rgb8;

    impure function load_palette return palette_words is
        file src : text open read_mode is G_PALETTE_FILE;
        variable row : line;
        variable table : palette_words;
        variable good : boolean;
    begin
        for i in table'range loop
            assert not endfile(src) report "Short palette at entry " & integer'image(i) severity failure;
            readline(src, row);
            hread(row, table(i), good);
            assert good and not is_x(table(i))
                report "Invalid RRGGBB at palette entry " & integer'image(i) severity failure;
            assert row'length = 0
                report "Extra characters at palette entry " & integer'image(i) severity failure;
        end loop;
        assert endfile(src) report "Expected exactly 30 palette entries" severity failure;
        return table;
    end function;

    type eye_boxes is array (0 to 3) of std_logic_vector(63 downto 0);

    impure function load_eye_boxes return eye_boxes is
        file src : text;
        variable row : line;
        variable table : eye_boxes := (others => (others => '0'));
        variable good : boolean;
    begin
        if G_EYE_WHITES then
            file_open(src, "eye_regions.hex", read_mode);
            for i in table'range loop
                readline(src, row);
                hread(row, table(i), good);
                assert good and not is_x(table(i)) report "Invalid eye region" severity failure;
            end loop;
            assert endfile(src) report "Expected four eye region words" severity failure;
            file_close(src);
        end if;
        return table;
    end function;
    constant boxes : eye_boxes := load_eye_boxes;

    type eye_curves is array (0 to 3) of std_logic_vector(163 downto 0);
    impure function load_eye_curves return eye_curves is
        file src : text;
        variable row : line;
        variable table : eye_curves := (others => (others => '0'));
        variable good : boolean;
    begin
        if G_EYE_CURVES then
            file_open(src, "eye_curves.hex", read_mode);
            for i in table'range loop
                readline(src, row);
                hread(row, table(i), good);
                assert good and not is_x(table(i)) report "Invalid eye contour" severity failure;
            end loop;
            assert endfile(src) report "Expected four eye contour words" severity failure;
            file_close(src);
        end if;
        return table;
    end function;
    constant curves : eye_curves := load_eye_curves;
    signal curve_mask, curve_cap, warm_mask : std_logic_vector(3 downto 0);

    function unpack(word : word24) return rgb8 is
    begin
        return (to_integer(unsigned(word(23 downto 16))),
                to_integer(unsigned(word(15 downto 8))),
                to_integer(unsigned(word(7 downto 0))));
    end function;

    function unpack(words : palette_words) return palette_colors is
        variable colors : palette_colors;
    begin
        for i in words'range loop
            colors(i) := unpack(words(i));
        end loop;
        return colors;
    end function;

    impure function read_rgb(file src : byte_file) return rgb8 is
        variable r, g, b : character;
    begin
        read(src, r);
        read(src, g);
        read(src, b);
        return (character'pos(r), character'pos(g), character'pos(b));
    end function;

    -- The DUT compares integer square roots. Every squared distance below the
    -- next perfect square ties the minimum when both roots truncate equally.
    function expected_word(pixel : rgb8; words : palette_words; colors : palette_colors) return word24 is
        type distances is array (1 to CENTROIDS) of natural;
        variable squared : distances;
        variable min_squared : natural := 3 * 255 * 255;
        variable dr, dg, db : integer;
        variable lo, mid : natural := 0;
        variable hi : positive := 442; -- 442^2 exceeds 3 * 255^2
    begin
        for i in colors'range loop
            dr := pixel.r - colors(i).r;
            dg := pixel.g - colors(i).g;
            db := pixel.b - colors(i).b;
            squared(i) := dr * dr + dg * dg + db * db;
            if squared(i) < min_squared then
                min_squared := squared(i);
            end if;
        end loop;
        while hi - lo > 1 loop
            mid := (hi + lo) / 2;
            if mid * mid > min_squared then
                hi := mid;
            else
                lo := mid;
            end if;
        end loop;
        for i in colors'range loop
            if squared(i) < hi * hi then
                return words(i); -- lowest slot wins within the same integer distance
            end if;
        end loop;
        report "Invalid reference distance" severity failure;
        return x"000000";
    end function;

    function flag(condition : boolean) return std_logic is
    begin
        if condition then
            return '1';
        end if;
        return '0';
    end function;

    signal clk          : std_logic := '0';
    signal rst_n        : std_logic := '0';
    signal pixel_in     : channel := CHANNEL_ZERO;
    signal pixel_out    : channel;
    signal write_addr   : natural := IDLE_ADDRESS;
    signal read_addr    : natural := IDLE_ADDRESS;
    signal lut_in       : word24 := (others => '0');
    signal lut_out      : std_logic_vector(31 downto 0);
    signal corrected_rgb : channel;
    type stage_counts is array (0 to 1) of natural;
    signal captured : stage_counts := (others => 0);
    signal loaded_palette : palette_words;
    signal load_start, load_window : std_logic := '0';
    signal palette_ready : std_logic;
    signal palette_slot : natural range 1 to CENTROIDS;
    signal palette_word : word24;
    signal checking : boolean := false;
begin
    clk <= not clk after 5 ns;

    palette_word <= loaded_palette(palette_slot);
    unpack_eye_controls : for i in curves'range generate
        curve_mask(i) <= curves(i)(160);
        curve_cap(i) <= curves(i)(161);
        warm_mask(i) <= curves(i)(162);
    end generate;

    loader : entity work.rgb_frame_palette_builder
        port map (
            clk => clk, rst_n => rst_n, start => load_start, window_safe => load_window,
            palette_slot => palette_slot, palette_word => palette_word,
            k_ind_w => write_addr, centroid_lut_in => lut_in, palette_ready => palette_ready
        );

    dut : entity work.rgb_stream
        generic map (G_WIDTH => G_WIDTH, G_HEIGHT => G_HEIGHT,
                     G_PREPROCESSED_INPUT => G_PREPROCESSED_INPUT,
                     G_PRESERVE_CAMERA_GAIN => G_PRESERVE_CAMERA_GAIN,
                     G_FEEDBACK_MATTE => G_FEEDBACK_MATTE, G_LIVE_MATTE => G_LIVE_MATTE, G_MATTE_SIX => G_MATTE_SIX, G_SURFACE_GRADE => G_SURFACE_GRADE)
        port map (
            clk => clk, rst_n => rst_n,
            rgb_streaming_pixels => pixel_in, pixel_out_rgb => pixel_out, corrected_rgb => corrected_rgb,
            centroid_lut_select => 16, -- direct RGB from active bank 2
            centroid_lut_in => lut_in, centroid_lut_out => lut_out,
            cfg_eye_enable => flag(G_EYE_WHITES),
            cfg_eye0_box => boxes(0), cfg_eye1_box => boxes(1),
            cfg_eye2_box => boxes(2), cfg_eye3_box => boxes(3),
            cfg_eye_curve_mask => curve_mask, cfg_eye_curve_cap => curve_cap,
            cfg_eye_glint_enable => flag(G_EYE_GLINTS), cfg_eye_warm_mask => warm_mask,
            cfg_eye0_curve => curves(0)(159 downto 0), cfg_eye1_curve => curves(1)(159 downto 0),
            cfg_eye2_curve => curves(2)(159 downto 0), cfg_eye3_curve => curves(3)(159 downto 0),
            k_ind_w => write_addr, k_ind_r => read_addr
        );

    stimulus : process
        file src : byte_file;
        variable words : palette_words;
        variable pixel : rgb8;
        file palette_dump : text;
        variable row : line;
        variable probe_index, probe_x, probe_y : natural;
    begin
        if not LIVE_ENABLED then
            words := load_palette;
            loaded_palette <= words;
        end if;
        wait until falling_edge(clk);
        rst_n <= '1';
        if G_TEST_GAPS then
            -- Reset with an accepted pixel still in the classifier. No part
            -- of that abandoned frame may emerge after reset is released.
            probe_index := 0;
            loop
                probe_x := probe_index mod G_WIDTH;
                probe_y := (probe_index / G_WIDTH) mod G_HEIGHT;
                pixel_in <= (valid => '1', sof => flag(probe_x = 0 and probe_y = 0),
                             eol => flag(probe_x = G_WIDTH-1),
                             eof => flag(probe_x = G_WIDTH-1 and probe_y = G_HEIGHT-1),
                             xcnt => probe_x, ycnt => probe_y, others => (others => '0'));
                wait until falling_edge(clk);
                exit when corrected_rgb.valid = '1';
                probe_index := probe_index + 1;
                assert probe_index < FRAME_DRAIN report "Preprocessor failed to produce reset probe" severity failure;
            end loop;
            wait until falling_edge(clk); -- classifier has accepted the probe
            pixel_in <= CHANNEL_ZERO;
            rst_n <= '0';
            wait until falling_edge(clk);
            rst_n <= '1';
            for i in 1 to 64 loop
                wait until falling_edge(clk);
                assert corrected_rgb.valid = '0' and pixel_out.valid = '0'
                    report "Stale corrected or clustered pixel after reset" severity failure;
            end loop;
        end if;
        if not LIVE_ENABLED then
            load_window <= '1';
            load_start <= '1';
            wait until falling_edge(clk);
            load_start <= '0';
            for i in 1 to CENTROIDS + 1 loop
                wait until falling_edge(clk);
            end loop;
            assert palette_ready = '1' and write_addr = IDLE_ADDRESS
                report "Palette load or final commit did not complete" severity failure;
            load_window <= '0';
            for i in words'range loop
                read_addr <= 61 - i;
                wait until falling_edge(clk);
                assert lut_out = x"00" & words(i)
                    report "Palette readback failed at entry " & integer'image(i) severity failure;
            end loop;
            read_addr <= IDLE_ADDRESS;

        end if;
        -- Allow reset-time histogram initialization even on a one-pixel image.
        for i in 1 to 1024 loop
            wait until falling_edge(clk);
        end loop;
        if G_FEEDBACK_MATTE and not G_PACKED_FRAMES then
            file_open(palette_dump, "feedback_banks.hex", write_mode);
        end if;
        checking <= true;
        for frame in 1 to G_FRAMES loop
            if frame=1 or not (LIVE_ENABLED and G_PREPROCESSED_INPUT) then
                file_open(src, G_INPUT_FILE, read_mode);
            end if;
            for y in 0 to G_HEIGHT - 1 loop
                for x in 0 to G_WIDTH - 1 loop
                    if G_TEST_GAPS and (x + 3*y) mod 7 = 0 then
                        pixel_in <= CHANNEL_ZERO;
                        wait until falling_edge(clk);
                    end if;
                    pixel := read_rgb(src);
                    pixel_in <= (valid => '1', sof => flag(x = 0 and y = 0),
                                 eol => flag(x = G_WIDTH - 1),
                                 eof => flag(x = G_WIDTH - 1 and y = G_HEIGHT - 1),
                                 xcnt => x, ycnt => y,
                                 red => std_logic_vector(to_unsigned(4 * pixel.r, 10)),
                                 green => std_logic_vector(to_unsigned(4 * pixel.g, 10)),
                                 blue => std_logic_vector(to_unsigned(4 * pixel.b, 10)));
                    wait until falling_edge(clk);
                end loop;
            end loop;
            if frame=G_FRAMES or not (LIVE_ENABLED and G_PREPROCESSED_INPUT) then
                assert endfile(src) report "Input exceeds configured geometry" severity failure;
                file_close(src);
            end if;
            pixel_in <= CHANNEL_ZERO;
            if not G_PACKED_FRAMES or frame = G_FRAMES then
                for i in 1 to FRAME_DRAIN loop
                    wait until falling_edge(clk);
                end loop;
                assert captured(0) = frame * FRAME_PIXELS report "Incomplete corrected frame" severity failure;
                assert captured(1) = frame * FRAME_PIXELS report "Incomplete clustered frame" severity failure;
            end if;
            if G_FEEDBACK_MATTE and not G_PACKED_FRAMES then
                for i in words'range loop
                    read_addr <= 61-i;
                    wait until falling_edge(clk);
                    assert not is_x(lut_out) report "Unknown feedback centroid" severity failure;
                    hwrite(row,lut_out(23 downto 0)); writeline(palette_dump,row);
                end loop;
                read_addr <= IDLE_ADDRESS;
            end if;
        end loop;
        if G_FEEDBACK_MATTE and not G_PACKED_FRAMES then file_close(palette_dump); end if;
        if LIVE_ENABLED then
            file_open(palette_dump, "live_palette.hex", write_mode);
            for i in words'range loop
                read_addr <= 61-i;
                wait until falling_edge(clk);
                assert not is_x(lut_out) report "Unknown live centroid" severity failure;
                hwrite(row,lut_out(23 downto 0)); writeline(palette_dump,row);
            end loop;
            file_close(palette_dump);
        end if;
        report "PASS: verified " & integer'image(G_FRAMES) & " frame(s), " &
               integer'image(FRAME_PIXELS) & " corrected and clustered pixels in the captured frame";
        report "RTL_FRAME_PASS";
        finish(0);
        wait;
    end process;

    -- Both monitors check every output marker, including idle clocks. The final
    -- frame is checked against the independent pre-cluster reference in RGB order.
    monitor_streams : for stage in 0 to 1 generate
        constant save_frame : boolean := stage = 1 or G_SAVE_IMAGE_BALANCE;
        signal sample : channel;
        signal count : natural := 0;
    begin
        sample <= corrected_rgb when stage = 0 else pixel_out;
        captured(stage) <= count;

        check_stream : process
            file reference_src : byte_file;
            file dst, previous_frame : byte_file;
            variable words : palette_words;
            variable colors : palette_colors;
            variable actual, expected : word24;
            variable reference_pixel : rgb8;
            variable index, x, y : natural;
        begin
            if G_MATTE_SIX and (stage = 1 or G_PREPROCESSED_INPUT) then
                file_open(reference_src, G_MATTE_REFERENCE_FILE, read_mode);
            else
                file_open(reference_src, G_REFERENCE_FILE, read_mode);
            end if;
            if stage = 1 then
                file_open(dst, G_OUTPUT_FILE, write_mode);
            elsif G_SAVE_IMAGE_BALANCE then
                file_open(dst, G_BALANCE_OUTPUT_FILE, write_mode);
            end if;
            if G_FEEDBACK_MATTE and stage=0 then
                file_open(previous_frame, "feedback_balance.rgb", write_mode);
            elsif LIVE_ENABLED and stage=0 then
                file_open(previous_frame, "previous_balance.rgb", write_mode);
            end if;
            wait until checking;
            if not LIVE_ENABLED then
                words := loaded_palette;
                colors := unpack(words);
            end if;
            loop
                wait until falling_edge(clk);
                if sample.valid = '1' then
                    assert count < FRAME_PIXELS * G_FRAMES report "Excess pixels at stage " & integer'image(stage) severity failure;
                    index := count mod FRAME_PIXELS;
                    x := index mod G_WIDTH;
                    y := index / G_WIDTH;
                    assert sample.sof = flag(index = 0) and sample.eol = flag(x = G_WIDTH-1)
                           and sample.eof = flag(index = FRAME_PIXELS-1)
                        report "Incorrect markers at stage " & integer'image(stage) & " pixel " & integer'image(count)
                        severity failure;
                    assert sample.xcnt = x and sample.ycnt = y
                        report "Incorrect coordinates at stage " & integer'image(stage) severity failure;
                    if LIVE_ENABLED and stage=0 and (G_FEEDBACK_MATTE or count / FRAME_PIXELS = G_FRAMES-2) then
                        actual := sample.red(9 downto 2) & sample.green(9 downto 2) & sample.blue(9 downto 2);
                        for i in 2 downto 0 loop
                            write(previous_frame, character'val(to_integer(unsigned(actual(8*i+7 downto 8*i)))));
                        end loop;
                        if index=FRAME_PIXELS-1 and (not G_FEEDBACK_MATTE or count+1=FRAME_PIXELS*G_FRAMES) then
                            file_close(previous_frame);
                        end if;
                    end if;
                    if count >= (G_FRAMES - 1) * FRAME_PIXELS then
                        reference_pixel := read_rgb(reference_src);
                        if stage = 0 then
                            expected := std_logic_vector(to_unsigned(reference_pixel.r, 8)) &
                                        std_logic_vector(to_unsigned(reference_pixel.g, 8)) &
                                        std_logic_vector(to_unsigned(reference_pixel.b, 8));
                        elsif not LIVE_ENABLED then
                            expected := expected_word(reference_pixel, words, colors);
                        end if;
                        actual := sample.red(9 downto 2) & sample.green(9 downto 2) & sample.blue(9 downto 2);
                        assert not is_x(actual) and (actual = expected or (stage=1 and LIVE_ENABLED)) and
                             (sample.red(1 downto 0) & sample.green(1 downto 0) & sample.blue(1 downto 0)) = "000000"
                            report "RGB mismatch at stage " & integer'image(stage) & " (" & integer'image(x) &
                                   "," & integer'image(y) & "): expected " & to_hstring(expected) & " got " & to_hstring(actual)
                            severity failure;
                        if save_frame then
                            for i in 2 downto 0 loop
                                write(dst, character'val(to_integer(unsigned(actual(8*i+7 downto 8*i)))));
                            end loop;
                        end if;
                        if stage = 1 and x = G_WIDTH - 1 and (y + 1) mod 128 = 0 then
                            report "Verified " & integer'image(y+1) & " / " & integer'image(G_HEIGHT) & " rows";
                        end if;
                        if index = FRAME_PIXELS - 1 then
                            assert endfile(reference_src) report "Corrected reference exceeds configured geometry" severity failure;
                            file_close(reference_src);
                            if save_frame then file_close(dst); end if;
                        end if;
                    end if;
                    count <= count + 1;
                else
                    assert sample.valid = '0' and sample.sof = '0' and sample.eol = '0' and sample.eof = '0'
                        report "Unexpected idle control at stage " & integer'image(stage) severity failure;
                end if;
            end loop;
        end process;
    end generate;
end architecture;
