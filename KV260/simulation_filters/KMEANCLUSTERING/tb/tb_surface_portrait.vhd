library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

entity tb_surface_portrait is
    generic (
        G_INPUT  : string := "images/PIC1_reference_balanced_2048x1152.bmp";
        G_OUTPUT : string := "results/PIC1_SurfacePortrait.bmp";
        W : positive := 2048;
        H : positive := 1152;
        PORTRAIT : boolean := true;
        LEGACY_PORTRAIT : boolean := false
    );
end entity;

architecture bench of tb_surface_portrait is
    signal test_passed : std_logic := '0';
    signal clk : std_logic := '0';
    signal reset_n : std_logic := '0';
    signal src : channel := CHANNEL_ZERO;
    signal src_ready,out_valid,sink,out_sof,out_eol,filtered : std_logic;
    signal out_data : std_logic_vector(31 downto 0);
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
    dut : entity work.surface_contour_select
        generic map (G_MAX_WIDTH=>W,G_MAX_HEIGHT=>H,G_PORTRAIT=>PORTRAIT,G_LEGACY_PORTRAIT=>LEGACY_PORTRAIT)
        port map (aclk=>clk,aresetn=>reset_n,enable=>'1',
                  dimensions=>std_logic_vector(to_unsigned(H,16)) & std_logic_vector(to_unsigned(W,16)),
                  s_axis_tdata=>"00" & src.red & src.green & src.blue,s_axis_tvalid=>src.valid,
                  s_axis_tready=>src_ready,s_axis_tuser=>src.sof,s_axis_tlast=>src.eol,
                  m_axis_tdata=>out_data,m_axis_tvalid=>out_valid,m_axis_tready=>sink,
                  m_axis_tuser=>out_sof,m_axis_tlast=>out_eol,filtered=>filtered);

    process
        file input : binary_file open read_mode is G_INPUT;
        file output : binary_file;
        variable header : header_t;
        variable pixels : frame_ptr := new frame(0 to W*H-1);
        variable received, sent, cycles : natural := 0;
        variable stalled, bubble : boolean := false;
        variable held : std_logic_vector(33 downto 0);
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
        while received<W*H loop
            sample:=CHANNEL_ZERO;
            if sent<W*H and not bubble then
                pixel:=pixels(sent);
                sample.valid:='1';
                sample.red:=pixel(23 downto 16) & "00";
                sample.green:=pixel(15 downto 8) & "00";
                sample.blue:=pixel(7 downto 0) & "00";
                if sent=0 then sample.sof:='1'; end if;
                if sent mod W=W-1 then sample.eol:='1'; end if;
            end if;
            src<=sample;
            sink<='0' when cycles mod 37=0 or cycles mod 37=1 else '1';
            wait until rising_edge(clk);
            if stalled then
                assert out_valid='1' and held=(out_sof & out_eol & out_data)
                    report "Output changed during backpressure" severity failure;
            end if;
            stalled:=out_valid='1' and sink='0';
            held:=out_sof & out_eol & out_data;
            bubble:=false;
            if src.valid='1' and src_ready='1' then
                sent:=sent+1;
                bubble:=sent mod 173=0;
            end if;
            if out_valid='1' and sink='1' then
                assert filtered='1' and received<sent and (out_sof='1')=(received=0)
                    and (out_eol='1')=(received mod W=W-1) severity failure;
                pixels(received):=out_data(29 downto 22) & out_data(19 downto 12) & out_data(9 downto 2);
                received:=received+1;
            end if;
            cycles:=cycles+1;
            assert cycles<20*(W+8)*(H+8) report "Raster timeout" severity failure;
        end loop;
        assert sent=W*H severity failure;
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
        report "PASS surface contour: " & integer'image(received) & " pixels";
        test_passed <= '1';
        wait for 0 ns;
        finish;
        wait;
    end process;
end architecture;
