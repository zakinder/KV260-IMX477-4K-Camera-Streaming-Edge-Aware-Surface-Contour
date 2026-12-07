library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.rgb_cluster_pkg.all;

entity tb_surface_route is end entity;

architecture bench of tb_surface_route is
    constant WIDTH  : positive := 27;
    constant HEIGHT : positive := 19;
    constant PIXELS : positive := WIDTH * HEIGHT;

    subtype rgb_word is std_logic_vector(23 downto 0);
    type frame_t is array(0 to PIXELS-1) of rgb_word;
    type triplet_t is array(0 to 2) of natural;
    type pair_t is array(0 to 1) of triplet_t;
    type counts_t is array(0 to 1) of natural;

    signal clk, rst_n, input_ready, output_ready, use_surface : std_logic := '0';
    signal input_pixel, output_pixel : channel := CHANNEL_ZERO;
    signal write_index, seed_select : natural := 0;
    signal write_color : rgb_word := (others => '0');
    signal ref_in_ready, ref_in_valid, ref_in_sof, ref_in_eol : std_logic := '0';
    signal ref_out_valid, ref_out_sof, ref_out_eol, reference_done : std_logic := '0';
    signal ref_in_rgb, ref_out_rgb : rgb_word := (others => '0');
    signal surface_reference : frame_t;
    signal test_passed : std_logic := '0';

    function pack(c : triplet_t) return rgb_word is
    begin
        return std_logic_vector(to_unsigned(c(0)*65536 + c(1)*256 + c(2), 24));
    end function;

    function unpack(p : rgb_word) return triplet_t is
    begin
        return (to_integer(unsigned(p(23 downto 16))), to_integer(unsigned(p(15 downto 8))),
                to_integer(unsigned(p(7 downto 0))));
    end function;

    function source_rgb(frame_no, position : natural) return rgb_word is
        constant x : natural := position mod WIDTH;
        constant y : natural := position / WIDTH;
    begin
        -- Ramps and step edges in both axes make a missing or repeated boundary visible.
        return pack(((3*x + 5*y + 53*frame_no + 201*(x/12)) mod 256,
                     (11*x + 7*y + 27*frame_no + 115*(y/8)) mod 256,
                     (5*x + 19*y + 31*frame_no) mod 256));
    end function;

    type seed_pairs_t is array(0 to 2, 0 to 1) of rgb_word;
    constant SEEDS : seed_pairs_t := (
        (x"180A22", x"CAAAC9"), (x"D01A0E", x"317CB8"), (x"25B52E", x"C219A6")
    );

    function nearest(p : rgb_word; centers : pair_t) return natural is
        constant c : triplet_t := unpack(p);
        variable d0, d1 : natural := 0;
    begin
        for j in c'range loop
            d0 := d0 + (c(j) - centers(0)(j))**2;
            d1 := d1 + (c(j) - centers(1)(j))**2;
        end loop;
        if d1 < d0 then return 1; else return 0; end if;
    end function;

    -- Compute one Lloyd update independently from the engine, including its
    -- lower-index tie rule, empty-cluster policy and half-up RGB rounding.
    function train(frame : frame_t; frame_no : natural) return pair_t is
        variable centers : pair_t := (unpack(SEEDS(frame_no,0)), unpack(SEEDS(frame_no,1)));
        variable sums : pair_t := (others => (others => 0));
        variable hits : counts_t := (others => 0);
        variable winner : natural;
        variable pixel : triplet_t;
    begin
        for i in frame'range loop
            winner := nearest(frame(i), centers);
            hits(winner) := hits(winner) + 1;
            pixel := unpack(frame(i));
            for j in pixel'range loop sums(winner)(j) := sums(winner)(j) + pixel(j); end loop;
        end loop;
        for k in centers'range loop
            if hits(k) > 0 then
                for j in centers(k)'range loop
                    centers(k)(j) := (sums(k)(j) + hits(k)/2) / hits(k);
                end loop;
            end if;
        end loop;
        return centers;
    end function;
begin
    clk <= not clk after 5 ns;
    rst_n <= '1' after 38 ns;
    dut : entity work.top_rgb_processing
        generic map (FILTER_ID => 4, FRAME_WIDTH => WIDTH, FRAME_HEIGHT => HEIGHT, COLORS => 2, ITERATIONS => 1)
        port map (
            clk => clk, rst_n => rst_n, rgb_streaming_pixels => input_pixel, frame_input_ready => input_ready,
            pixel_out_rgb => output_pixel, frame_output_ready => output_ready, use_surface => use_surface,
            centroid_lut_select => seed_select, centroid_lut_in => write_color,
            k_ind_w => write_index, centroid_lut_out => open
        );

    -- Separate Filter_Num_1 core, without the source selector, for the middle frame.
    reference_core : entity work.pic2_filter_axis
        generic map (G_WIDTH => WIDTH, G_HEIGHT => HEIGHT)
        port map (
            aclk => clk, aresetn => rst_n, active_width => std_logic_vector(to_unsigned(WIDTH, 16)),
            active_height => std_logic_vector(to_unsigned(HEIGHT, 16)),
            s_axis_tdata => ref_in_rgb, s_axis_tvalid => ref_in_valid, s_axis_tready => ref_in_ready,
            s_axis_tuser => ref_in_sof, s_axis_tlast => ref_in_eol,
            m_axis_tdata => ref_out_rgb, m_axis_tvalid => ref_out_valid, m_axis_tready => '1',
            m_axis_tuser => ref_out_sof, m_axis_tlast => ref_out_eol
        );

    drive_reference : process
    begin
        wait until rst_n = '1';
        for i in 0 to PIXELS-1 loop
            ref_in_rgb <= source_rgb(1, i);
            ref_in_valid <= '1';
            ref_in_sof <= '1' when i = 0 else '0';
            ref_in_eol <= '1' when i mod WIDTH = WIDTH-1 else '0';
            loop
                wait until rising_edge(clk);
                exit when ref_in_ready = '1';
            end loop;
        end loop;
        ref_in_valid <= '0';
        wait;
    end process;

    capture_reference : process
    begin
        for i in 0 to PIXELS-1 loop
            loop
                wait until rising_edge(clk);
                exit when ref_out_valid = '1';
            end loop;
            assert (ref_out_sof = '1') = (i = 0) and (ref_out_eol = '1') = (i mod WIDTH = WIDTH-1)
                report "Reference SOF/EOL misaligned" severity failure;
            surface_reference(i) <= ref_out_rgb;
        end loop;
        reference_done <= '1';
        wait;
    end process;

    drive_frames : process
        variable beat : channel;
        variable color : rgb_word;
        variable route_at_sof : std_logic;
    begin
        wait until rst_n = '1';
        for frame_no in 0 to 2 loop
            -- No reset or wait for previous output. The middle frame goes
            -- through the surface core. The two adjacent frames bypass it.
            input_pixel <= CHANNEL_ZERO;
            route_at_sof := '1' when frame_no = 1 else '0';
            for k in 0 to 1 loop
                write_index <= k+1;
                write_color <= SEEDS(frame_no,k);
                wait until rising_edge(clk);
            end loop;
            write_index <= 0;
            seed_select <= 1;
            for i in 0 to PIXELS-1 loop
                if i mod 13 = 5 then
                    input_pixel <= CHANNEL_ZERO;
                    wait until rising_edge(clk);
                end if;
                color := source_rgb(frame_no, i);
                beat := CHANNEL_ZERO;
                beat.red := color(23 downto 16) & "00";
                beat.green := color(15 downto 8) & "00";
                beat.blue := color(7 downto 0) & "00";
                beat.xcnt := i mod WIDTH;
                beat.ycnt := i/WIDTH;
                beat.valid := '1';
                if i = 0 then beat.sof := '1'; end if;
                if i mod WIDTH = WIDTH-1 then beat.eol := '1'; end if;
                if i = PIXELS-1 then beat.eof := '1'; end if;
                input_pixel <= beat;
                use_surface <= route_at_sof when i = 0 else not route_at_sof;
                loop
                    wait until rising_edge(clk);
                    exit when input_ready = '1';
                end loop;

                -- Change the host selector and overwrite both seed entries
                -- before the delayed surface SOF reaches the clustering engine.
                case i is
                    when 0 => seed_select <= 0; write_index <= 1; write_color <= x"070707";
                    when 1 => write_index <= 2; write_color <= x"F8F8F8";
                    when 2 => write_index <= 0;
                    when others => null;
                end case;
            end loop;
        end loop;
        input_pixel <= CHANNEL_ZERO;
        wait;
    end process;

    stall_sink : process(clk)
        variable cycles : natural := 0;
    begin
        if rising_edge(clk) then
            cycles := cycles + 1;
            output_ready <= '0' when cycles mod 11 < 3 else '1';
        end if;
    end process;

    check_frames : process
        variable frame : frame_t;
        variable centers : pair_t;
        variable actual, expected : rgb_word;
    begin
        for frame_no in 0 to 2 loop
            if frame_no = 1 then
                if reference_done /= '1' then wait until reference_done = '1'; end if;
                frame := surface_reference;
            else
                for i in frame'range loop frame(i) := source_rgb(frame_no, i); end loop;
            end if;
            centers := train(frame, frame_no);
            for i in frame'range loop
                loop
                    wait until rising_edge(clk);
                    exit when output_pixel.valid = '1' and output_ready = '1';
                end loop;
                expected := pack(centers(nearest(frame(i), centers)));
                actual := output_pixel.red(9 downto 2) & output_pixel.green(9 downto 2) &
                          output_pixel.blue(9 downto 2);
                assert actual = expected report "Color mismatch in frame " & integer'image(frame_no) &
                    " at (" & integer'image(i mod WIDTH) & "," & integer'image(i/WIDTH) & "): got " &
                    to_hstring(actual) & ", expected " & to_hstring(expected) severity failure;
                assert output_pixel.xcnt = i mod WIDTH and output_pixel.ycnt = i/WIDTH and
                    (output_pixel.sof = '1') = (i = 0) and (output_pixel.eol = '1') = (i mod WIDTH = WIDTH-1) and
                    (output_pixel.eof = '1') = (i = PIXELS-1) report "Output raster misaligned" severity failure;
            end loop;
        end loop;
        report "PASS: bypass/surface/bypass, all pixels and borders, independent Lloyd and SOF seed snapshot";
        test_passed <= '1';
        wait for 0 ns;
        finish;
        wait;
    end process;

    watchdog : process
    begin
        wait for 1 ms;
        assert false report "Surface routing test timed out" severity failure;
    end process;
end architecture;
