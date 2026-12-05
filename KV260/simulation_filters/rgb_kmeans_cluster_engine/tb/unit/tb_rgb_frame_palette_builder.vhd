library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.rgb_cluster_pkg.all;

entity tb_rgb_frame_palette_builder is
end entity;

architecture sim of tb_rgb_frame_palette_builder is
    signal clk, rst_n, start, window_safe, palette_ready : std_logic := '0';
    signal slot : natural range 1 to 30;
    signal write_addr : natural;
    signal read_addr : natural := 255;
    signal write_word, rom_word : std_logic_vector(23 downto 0);
    signal read_word : std_logic_vector(31 downto 0);
    signal variant : natural range 1 to 2 := 1;

    function entry(i, v : natural) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(v * 65536 + i * 256 + (31 - i), 24));
    end function;
begin
    clk <= not clk after 5 ns;
    rom_word <= entry(slot, variant);
    loader : entity work.rgb_frame_palette_builder
        port map (clk, rst_n, start, window_safe, slot, rom_word,
                  write_addr, write_word, palette_ready);
    engine : entity work.rgb_kmeans_cluster_engine
        port map (clk => clk, rst_n => rst_n, rgb_streaming_pixels => CHANNEL_ZERO,
                  centroid_lut_select => 16, centroid_lut_in => write_word,
                  centroid_lut_out => read_word, k_ind_w => write_addr,
                  k_ind_r => read_addr, pixel_out_rgb => open);
    process
        procedure tick is
        begin
            wait until falling_edge(clk);
        end procedure;
    begin
        tick;
        rst_n <= '1';
        for v in 1 to 2 loop
            variant <= v;
            -- Request while busy with the previous frame: no early writes.
            window_safe <= '0';
            start <= '1';
            tick;
            assert write_addr = 255 severity failure;
            window_safe <= '1';
            tick;
            start <= '0';
            for i in 1 to 30 loop
                if i = 15 then
                    window_safe <= '0';
                    tick;
                    assert write_addr = 255 and slot = i and palette_ready = '0' severity failure;
                    window_safe <= '1';
                    wait for 1 ns;
                end if;
                assert write_addr = 61 - i and write_word = entry(i,v)
                       and palette_ready = '0' severity failure;
                tick;
            end loop;
            assert write_addr = 31 and write_word = entry(30,v) and palette_ready = '0' severity failure;
            tick;
            assert write_addr = 255 and palette_ready = '1' severity failure;
            window_safe <= '0';
            for i in 1 to 30 loop
                read_addr <= 61 - i;
                tick;
                assert read_word = x"00" & entry(i,v) and write_addr = 255
                    report "Incorrect active palette at slot " & integer'image(i) severity failure;
            end loop;
        end loop;
        report "RGB_FRAME_PALETTE_BUILDER_PASS";
        finish;
        wait;
    end process;
end architecture;
