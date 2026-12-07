library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.rgb_cluster_pkg.all;

entity tb_kmeans_features is
end entity;

architecture bench of tb_kmeans_features is
    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal learned_done : std_logic_vector(1 to 2) := "00";
    signal legacy_done, test_passed : std_logic := '0';

    subtype rgb_word is std_logic_vector(23 downto 0);
    type words_t is array (0 to 5) of rgb_word;
    type values_t is array (0 to 5) of natural;
    constant w : positive := 3;
    constant h : positive := 2;

    -- Colors lie on a straight RGB line. Distance squared is 3*(a-b)**2.
    function color(x : natural) return rgb_word is
    begin
        return std_logic_vector(to_unsigned(x, 8)) &
               std_logic_vector(to_unsigned(x+2, 8)) &
               std_logic_vector(to_unsigned(200-x, 8));
    end function;

    function colors(values : values_t) return words_t is
        variable result : words_t;
    begin
        for i in values'range loop result(i) := color(values(i)); end loop;
        return result;
    end function;

    function input_pixel(rgb : rgb_word; position : natural) return channel is
        variable p : channel := CHANNEL_ZERO;
    begin
        p.red := rgb(23 downto 16) & "00";
        p.green := rgb(15 downto 8) & "00";
        p.blue := rgb(7 downto 0) & "00";
        p.valid := '1';
        p.xcnt := position mod w;
        p.ycnt := position/w;
        if position=0 then p.sof := '1'; end if;
        if position mod w = w-1 then p.eol := '1'; end if;
        if position = w*h-1 then p.eof := '1'; end if;
        return p;
    end function;

    procedure tick(signal clock : in std_logic) is
    begin
        wait until rising_edge(clock);
        wait for 1 ns;
    end procedure;
begin
    clk <= not clk after 5 ns;
    rst_n <= '1' after 30 ns;

    passes : for pass_count in 1 to 2 generate
        signal src, dst : channel := CHANNEL_ZERO;
        signal in_ready, out_ready : std_logic := '0';
        signal read_slot, write_slot : natural := 0;
        signal selection : natural := 1;
        signal write_data : rgb_word := (others => '0');
        signal read_data : std_logic_vector(31 downto 0);
    begin
        dut : entity work.rgb_frame_kmeans
            generic map (W => w, H => h, COLORS => 2, ITERATIONS => pass_count, CARTOON => false)
            port map (clk => clk, rst_n => rst_n, src => src, seed_select => selection,
                      seed_data => write_data, readback => read_data, wr_index => write_slot,
                      rd_index => read_slot, dst => dst, input_ready => in_ready, output_ready => out_ready);

        stimulus : process
            constant two_color : values_t := (0, 0, 0, 20, 20, 20);
            constant training : values_t := (0, 20, 44, 80, 120, 180);
            constant tie_scene : values_t := (10, 0, 20, 20, 20, 20);
            variable first, second, temp : rgb_word;

            procedure put(slot : positive; data : rgb_word) is
            begin
                write_slot <= slot;
                write_data <= data;
                tick(clk);
                write_slot <= 0;
            end procedure;

            procedure get(slot : natural; variable data : out rgb_word) is
            begin
                read_slot <= slot;
                tick(clk);
                data := read_data(23 downto 0);
            end procedure;

            procedure check_status(expected : std_logic_vector(2 downto 0)) is
            begin
                read_slot <= 250;
                tick(clk);
                assert read_data(2 downto 0)=expected
                    report "Incorrect learned/seed/completeness status" severity failure;
            end procedure;

            procedure feed_words(values : words_t; disturb_seeds : boolean := false) is
            begin
                for i in values'range loop
                    if i mod 2=0 then
                        src <= CHANNEL_ZERO;
                        tick(clk);
                    end if;
                    if i=1 and disturb_seeds then
                        -- A host write after SOF must only affect a future capture.
                        put(1, color(180));
                    end if;
                    assert in_ready='1' report "Unexpected capture stall" severity failure;
                    src <= input_pixel(values(i), i);
                    tick(clk);
                    src <= CHANNEL_ZERO;
                end loop;
                assert in_ready='0' report "Frame accepted while training" severity failure;
                while dst.valid/='1' loop tick(clk); end loop;
            end procedure;

            procedure feed(values : values_t; disturb_seeds : boolean := false) is
            begin
                feed_words(colors(values), disturb_seeds);
            end procedure;

            procedure collect_words(expected : words_t) is
                variable held, wanted : channel;
            begin
                for i in expected'range loop
                    while dst.valid/='1' loop tick(clk); end loop;
                    held := dst;
                    wanted := input_pixel(expected(i), i);
                    assert held.red=wanted.red and held.green=wanted.green and held.blue=wanted.blue
                        report "Incorrect RGB at sample " & integer'image(i) &
                               " for ITERATIONS=" & integer'image(pass_count) severity failure;
                    assert held.xcnt=wanted.xcnt and held.ycnt=wanted.ycnt and
                           held.sof=wanted.sof and held.eol=wanted.eol and held.eof=wanted.eof
                        report "Frame coordinates/markers out of order" severity failure;
                    for stall in 0 to i mod 3 loop
                        tick(clk);
                        assert dst=held report "Pixel or sideband changed during stall" severity failure;
                        assert in_ready='0' report "Premature next frame admission" severity failure;
                    end loop;
                    out_ready <= '1';
                    tick(clk);
                    out_ready <= '0';
                end loop;
                assert in_ready='1' report "Capture failed to reopen after EOF" severity failure;
            end procedure;
            procedure collect(expected : values_t) is
            begin
                collect_words(colors(expected));
            end procedure;

            -- Three exact A pixels, two exact B pixels, and one probe nearest to B.
            -- The exact rounded mean of (B, B, probe) is supplied independently.
            procedure probe_distance(a, b, probe, mean_b : rgb_word) is
            begin
                put(1, a);
                put(2, b);
                feed_words((a, a, a, b, b, probe));
                get(1, first);
                get(2, second);
                assert first=a and second=mean_b report "Incorrect RGB distance metric" severity failure;
                collect_words((a, a, a, mean_b, mean_b, mean_b));
            end procedure;
        begin
            wait until rst_n='1';
            -- One written slot is an incomplete seed bank and must fall back to frame samples.
            put(1, color(175));
            feed(two_color);
            check_status("001");
            get(1, first);
            get(2, second);
            if first=color(20) then temp:=first; first:=second; second:=temp; end if;
            assert first=color(0) and second=color(20) report "Image-derived seeds/means" severity failure;
            collect(two_color);

            -- Direct loopback of both completed RGB entries, ordered low/high.
            put(1, first);
            put(2, second);
            feed(training, true);
            check_status("111");
            get(1, first);
            get(2, second);
            if pass_count=1 then
                -- Starting from 0 and 20, the first assignment is {0}, {20,44,80,120,180}.
                assert first=color(0) and second=color(89) report "One-pass rounded means" severity failure;
                collect((0, 0, 0, 89, 89, 89));
            else
                -- Centroids 0 and 89 move the split to {0,20,44}, {80,120,180}.
                assert first=color(21) and second=color(127) report "Second Lloyd update missing" severity failure;
                collect((21, 21, 21, 127, 127, 127));
            end if;

            put(1, color(0));
            put(2, color(20));
            feed(tie_scene);
            get(1, first);
            get(2, second);
            -- The equidistant 10 sample contributes to lower slot 1, yielding mean 5.
            assert first=color(5) and second=color(20) report "Unstable Euclidean tie break" severity failure;
            collect((5, 5, 20, 20, 20, 20));

            -- A completely different scene trains the occupied slot and preserves the empty one.
            feed((others=>150));
            get(1, first);
            get(2, second);
            assert first=color(0) and second=color(150) report "Empty cluster or stale frame state" severity failure;
            collect((others=>150));
            -- Probe RGB(20,20,20) is 7 vs 10 units away in L1, but 49 vs 36 squared.
            probe_distance(x"0D1414", x"101012", x"141414", x"111113");
            -- Squared distances 27 and 26 have identical truncated square roots.
            probe_distance(x"111111", x"0F1314", x"141414", x"111314");
            learned_done(pass_count) <= '1';
            wait;
        end process;
    end generate;

    stored : block
        signal src, dst : channel := CHANNEL_ZERO;
        signal address, write_address : natural := 999;
        signal rdata : std_logic_vector(31 downto 0);
        signal wdata : rgb_word := (others=>'0');
    begin
        dut : entity work.rgb_kmeans_cluster_engine
            port map (clk=>clk, rst_n=>rst_n, rgb_streaming_pixels=>src, centroid_lut_select=>0,
                      centroid_lut_in=>wdata, k_ind_w=>write_address, k_ind_r=>address,
                      centroid_lut_out=>rdata, pixel_out_rgb=>dst);

        stimulus : process
            variable n : natural := 0;
            variable want : channel;
        begin
            wait until rst_n='1';
            write_address <= 5; address <= 5; wdata <= x"F09030";
            for i in 1 to 4 loop tick(clk); end loop;
            assert rdata=x"00F09030" report "Legacy writable LUT readback failed" severity failure;
            write_address <= 220;
            for i in 1 to 3 loop tick(clk); end loop;
            assert rdata/=x"00F09030" report "Legacy constant profile failed to activate" severity failure;
            write_address <= 999;
            address <= 251;
            tick(clk);
            assert rdata(31 downto 24)=x"54" report "Legacy diagnostic bank not preserved" severity failure;

            -- Include invalid cycles between pixels and check every output control flag.
            for i in 0 to 55 loop
                src <= CHANNEL_ZERO;
                if i<=10 and i mod 2=0 then src <= input_pixel(color(30+i), i/2); end if;
                tick(clk);
                if dst.valid='1' then
                    assert n<w*h report "Duplicate legacy result" severity failure;
                    want := input_pixel(color(0), n);
                    assert dst.sof=want.sof and dst.eol=want.eol and dst.eof=want.eof
                        report "Legacy streaming marker mismatch" severity failure;
                    n := n+1;
                end if;
            end loop;
            assert n=w*h report "Legacy datapath dropped pixels" severity failure;
            legacy_done <= '1';
            wait;
        end process;
    end block;

    process
    begin
        wait until learned_done="11" and legacy_done='1';
        report "PASS: current-frame Lloyd means, iteration count, feedback, tie, empty cluster, stalls and legacy LUT";
        test_passed <= '1';
        wait for 0 ns;
        finish;
        wait;
    end process;

    process
    begin
        wait for 1 ms;
        assert false report "Feature test timed out" severity failure;
    end process;
end architecture;
