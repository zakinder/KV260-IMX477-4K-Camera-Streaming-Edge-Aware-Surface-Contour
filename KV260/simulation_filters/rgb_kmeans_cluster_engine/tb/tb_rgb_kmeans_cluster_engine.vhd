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
        G_PALETTE_FILE : string   := "palette.hex"
    );
end entity;

architecture sim of tb_rgb_kmeans_cluster_engine is
    constant FRAME_PIXELS : positive := G_WIDTH * G_HEIGHT;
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
    signal output_count : natural := 0;
    signal loaded_palette : palette_words;
begin
    clk <= not clk after 5 ns;

    dut : entity work.rgb_kmeans_cluster_engine
        port map (
            clk => clk, rst_n => rst_n,
            rgb_streaming_pixels => pixel_in, pixel_out_rgb => pixel_out,
            centroid_lut_select => 16, -- direct RGB from active bank 2
            centroid_lut_in => lut_in, centroid_lut_out => lut_out,
            k_ind_w => write_addr, k_ind_r => read_addr
        );

    stimulus : process
        file src : byte_file;
        variable words : palette_words;
        variable pixel : rgb8;
    begin
        file_open(src, G_INPUT_FILE, read_mode);
        words := load_palette;
        loaded_palette <= words;
        wait until falling_edge(clk);
        rst_n <= '1';
        for i in words'range loop
            write_addr <= 61 - i;
            lut_in <= words(i);
            wait until falling_edge(clk);
        end loop;
        -- The active bank captures the previous shadow contents at each write
        -- edge. Repeat the last write so entry 30 also reaches the active bank.
        wait until falling_edge(clk);
        write_addr <= IDLE_ADDRESS;
        for i in words'range loop
            read_addr <= 61 - i;
            wait until falling_edge(clk);
            assert lut_out = x"00" & words(i)
                report "Palette readback failed at entry " & integer'image(i) severity failure;
        end loop;
        read_addr <= IDLE_ADDRESS;

        for y in 0 to G_HEIGHT - 1 loop
            for x in 0 to G_WIDTH - 1 loop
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
            pixel_in <= CHANNEL_ZERO;
            wait until falling_edge(clk); -- one blank clock between scanlines
        end loop;
        assert endfile(src) report "Input has more pixels than G_WIDTH * G_HEIGHT" severity failure;
        file_close(src);

        for i in 1 to 64 loop -- allow the full pipeline to drain and detect excess output
            wait until falling_edge(clk);
        end loop;
        assert output_count = FRAME_PIXELS report "Incomplete RTL output" severity failure;
        report "PASS: verified " & integer'image(output_count) & " RTL pixels";
        report "RTL_FRAME_PASS";
        finish(0);
        wait;
    end process;

    capture : process
        file reference_src : byte_file;
        file dst : byte_file;
        variable words : palette_words;
        variable colors : palette_colors;
        variable actual, expected : word24;
        variable x, y : natural;
    begin
        file_open(reference_src, G_INPUT_FILE, read_mode);
        file_open(dst, G_OUTPUT_FILE, write_mode);
        wait until rst_n = '1';
        words := loaded_palette;
        colors := unpack(words);
        loop
            wait until falling_edge(clk);
            if pixel_out.valid = '1' then
                assert output_count < FRAME_PIXELS report "Excess valid RTL pixel" severity failure;
                x := output_count mod G_WIDTH;
                y := output_count / G_WIDTH;
                assert pixel_out.sof = flag(output_count = 0) and
                       pixel_out.eol = flag(x = G_WIDTH - 1) and
                       pixel_out.eof = flag(output_count = FRAME_PIXELS - 1)
                    report "Incorrect frame marker at (" & integer'image(x) & "," & integer'image(y) & ")"
                    severity failure;
                actual := pixel_out.red(9 downto 2) & pixel_out.green(9 downto 2) & pixel_out.blue(9 downto 2);
                expected := expected_word(read_rgb(reference_src), words, colors);
                assert actual = expected and
                       (pixel_out.red(1 downto 0) & pixel_out.green(1 downto 0) & pixel_out.blue(1 downto 0)) = "000000"
                    report "RGB mismatch at (" & integer'image(x) & "," & integer'image(y) &
                           "): expected " & to_hstring(expected) & ", received " & to_hstring(actual)
                    severity failure;
                for i in 2 downto 0 loop
                    write(dst, character'val(to_integer(unsigned(actual(8 * i + 7 downto 8 * i)))));
                end loop;
                output_count <= output_count + 1;
                if x = G_WIDTH - 1 and (y + 1) mod 128 = 0 then
                    report "Verified " & integer'image(y + 1) & " / " & integer'image(G_HEIGHT) & " rows";
                end if;
                if output_count + 1 = FRAME_PIXELS then
                    file_close(reference_src);
                    file_close(dst);
                end if;
            else
                assert pixel_out.valid = '0' and pixel_out.sof = '0' and pixel_out.eol = '0' and pixel_out.eof = '0'
                    report "Unexpected output control while idle" severity failure;
            end if;
        end loop;
    end process;
end architecture;
