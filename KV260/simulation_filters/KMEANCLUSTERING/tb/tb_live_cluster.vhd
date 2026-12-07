library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

entity tb_live_cluster is
    generic (
        G_INPUT  : string := "images/PIC1_reference_balanced_2048x1152.bmp";
        G_OUTPUT : string := "results/PIC1_LiveCluster.bmp";
        W : positive := 2048;
        H : positive := 1152
    );
end entity;

architecture bench of tb_live_cluster is
    signal test_passed : std_logic := '0';
    signal clk : std_logic := '0';
    signal reset_n : std_logic := '0';
    signal color_family : natural range 0 to 7 := 0;
    signal src, dst : channel := CHANNEL_ZERO;
    type binary_file is file of character;
    subtype rgb24 is std_logic_vector(23 downto 0);
    type frame is array(natural range <>) of rgb24;
    type frame_ptr is access frame;
    type header_t is array(0 to 53) of character;
    constant ROW_PAD : natural := (4 - W*3 mod 4) mod 4;

    function field(header : header_t; first, count : natural) return natural is
        variable value : natural := 0;
    begin
        for i in 0 to count-1 loop
            value := value + character'pos(header(first+i)) * 256**i;
        end loop;
        return value;
    end function;
begin
    clk <= not clk after 5 ns;
    dut : entity work.top_live_cluster
        port map (clk => clk, rst_n => reset_n, source => src, color_family => color_family,
                  centroid_lut_in => (others => '0'), k_ind_w => 0, k_ind_r => 0,
                  centroid_lut_out => open, result => dst);

    process
        file input : binary_file open read_mode is G_INPUT;
        file output : binary_file;
        variable header : header_t;
        variable pixels : frame_ptr := new frame(0 to W*H-1);
        variable received : natural := 0;
        variable sample : channel;
        variable octet : character;
        variable row : natural;
        variable top_down : boolean;
        variable pixel : rgb24;
    begin
        for i in header'range loop read(input,header(i)); end loop;
        assert header(0)='B' and header(1)='M' and field(header,10,4)=54
           and field(header,14,4)=40 and field(header,26,2)=1 and field(header,28,2)=24
           and field(header,30,4)=0 and field(header,18,4)=W
            report "Expected a 54-byte, uncompressed 24-bit BMP header and matching width" severity failure;
        top_down := character'pos(header(25)) >= 128;
        if top_down then
            assert field(header,22,3)=2**24-H and character'pos(header(25))=255
                report "BMP height mismatch" severity failure;
        else
            assert field(header,22,4)=H report "BMP height mismatch" severity failure;
        end if;
        for y in 0 to H-1 loop
            row := y;
            if not top_down then row := H-1-y; end if;
            for x in 0 to W-1 loop
                for ch in 0 to 2 loop
                    read(input,octet);
                    pixels(row*W+x)(8*ch+7 downto 8*ch) :=
                        std_logic_vector(to_unsigned(character'pos(octet),8));
                end loop;
            end loop;
            for pad in 1 to ROW_PAD loop read(input,octet); end loop;
        end loop;
        file_close(input);

        wait for 40 ns;
        reset_n <= '1';
        -- Capture after each input edge; output trails input by three cycles.
        for i in 0 to W*H+3 loop
            if i < W*H then
                pixel := pixels(i);
                sample := CHANNEL_ZERO;
                sample.valid := '1';
                sample.red   := pixel(23 downto 16) & "00";
                sample.green := pixel(15 downto 8) & "00";
                sample.blue  := pixel(7 downto 0) & "00";
                sample.xcnt := i mod W;
                sample.ycnt := i / W;
                if i=0 then sample.sof := '1'; end if;
                if i mod W=W-1 then sample.eol := '1'; end if;
                if i=W*H-1 then sample.eof := '1'; end if;
                src <= sample;
                color_family <= family(unpack(pixel));
            else
                src <= CHANNEL_ZERO;
            end if;
            wait until rising_edge(clk);
            wait until falling_edge(clk);
            if dst.valid='1' then
                assert received < W*H and dst.xcnt=received mod W and dst.ycnt=received/W
                    and (dst.sof='1')=(received=0) and (dst.eol='1')=(received mod W=W-1)
                    and (dst.eof='1')=(received=W*H-1) severity failure;
                pixels(received) := dst.red(9 downto 2) & dst.green(9 downto 2) & dst.blue(9 downto 2);
                received := received + 1;
            end if;
        end loop;
        assert received=W*H severity failure;
        file_open(output,G_OUTPUT,write_mode);
        for i in header'range loop write(output,header(i)); end loop;
        for y in 0 to H-1 loop
            row := y;
            if not top_down then row := H-1-y; end if;
            for x in 0 to W-1 loop
                pixel := pixels(row*W+x);
                for ch in 0 to 2 loop
                    write(output,character'val(to_integer(unsigned(pixel(8*ch+7 downto 8*ch)))));
                end loop;
            end loop;
            for pad in 1 to ROW_PAD loop write(output,character'val(0)); end loop;
        end loop;
        file_close(output);
        report "PASS live cluster: " & integer'image(received) & " pixels";
        test_passed <= '1';
        wait for 0 ns;
        finish;
        wait;
    end process;
end architecture;
