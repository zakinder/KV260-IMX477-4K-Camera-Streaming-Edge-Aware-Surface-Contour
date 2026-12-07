library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.rgb_cluster_pkg.all;
use work.feedback_profiles.all;
use work.rgb_k_range_lut_pkg.all;
use work.rgb_live_matte_pkg.all;

entity tb_feedback is
    generic (
        G_INPUT  : string := "images/PIC1_reference_balanced_2048x1152.bmp";
        G_OUTPUT : string := "results/PIC1_filtered.bmp";
        W : positive := 2048;
        H : positive := 1152;
        RANK_MODE : boolean := false; TEST_RESIZE : boolean := false; RED_LIFT : natural := 36; GREEN_LIFT : natural := 12
    );
end entity;

architecture bench of tb_feedback is
    signal clk : std_logic := '0';
    signal reset_n, input_ready, output_ready : std_logic := '0';
    signal src, dst : channel := CHANNEL_ZERO;
    function selected_lut return rgb_k_range is
    begin
        if RANK_MODE then return k_lut_max_mid_min_Profile18_Extra_Flat_Cartoon;
        else return PORTRAIT_LUT; end if;
    end;
    function size_k return positive is
    begin if RANK_MODE then return 30;else return 24;end if;end;
    constant K : positive := size_k;
    constant PROFILE : rgb_k_range(0 to 30) := selected_lut;
    signal bus_slot : natural;
    signal budget : natural range 0 to 30 := 0;
    signal bus_color : std_logic_vector(23 downto 0);
    signal test_passed : std_logic := '0';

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
    dut : entity work.top_palette_feedback
        generic map(W=>W,H=>H,K=>K,CARTOON=>not RANK_MODE,ORDERED=>RANK_MODE,PROFILE=>PROFILE, RESIZE=>TEST_RESIZE)
        port map(clk,reset_n,src,input_ready,dst,output_ready,bus_slot,bus_color,budget);

    process
        file input : binary_file open read_mode is G_INPUT;
        file output : binary_file;
        variable header : header_t;
        variable pixels : frame_ptr := new frame(0 to W*H-1);
        variable palette : frame(1 to K);
        variable rendered : frame_ptr := new frame(0 to W*H-1);
        variable sent,received,cycles : natural;
        variable prev : channel;
        variable blocked : boolean;
        variable expected : rgb8;
        variable lane : integer;
        variable sample : channel;
        variable octet : character;
        variable row : natural;
        variable top_down, found : boolean;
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
        for j in 1 to K loop palette(j):=pack(entry_color(PROFILE,j)); end loop;
        for frame_no in 1 to 3 loop
            sent:=0;received:=0;cycles:=0;blocked:=false;
            if TEST_RESIZE and frame_no=1 then budget<=K-1; else budget<=0; end if;
            while received<W*H loop
                sample:=CHANNEL_ZERO;
                if sent<W*H and cycles mod 149/=148 then
                    pixel:=pixels(sent);sample.valid:='1';
                    expected:=unpack(pixel);
                    if frame_no>=2 then
                        expected(0):=minimum(255,expected(0)+RED_LIFT);
                        expected(1):=minimum(255,expected(1)+GREEN_LIFT);
                    end if;
                    pixel:=pack(expected);
                    sample.red:=pixel(23 downto 16)&"00"; sample.green:=pixel(15 downto 8)&"00";
                    sample.blue:=pixel(7 downto 0)&"00";sample.xcnt:=sent mod W;sample.ycnt:=sent/W;
                    if sent=0 then sample.sof:='1';end if;
                    if sent mod W=W-1 then sample.eol:='1';end if;
                    if sent=W*H-1 then sample.eof:='1';end if;
                end if;
                -- A stalled source beat must remain offered until accepted.
                if src.valid='0' or input_ready='1' or cycles=0 then src<=sample; end if;
                if cycles mod 101=100 then output_ready<='0';else output_ready<='1';end if;
                wait until rising_edge(clk);
                if src.valid='1' and input_ready='1' then sent:=sent+1;end if;
                if blocked then assert prev=dst report "Unstable stalled output" severity failure;end if;
                prev:=dst;blocked:=dst.valid='1' and output_ready='0';
                if dst.valid='1' and output_ready='1' then
                    assert dst.xcnt=received mod W and dst.ycnt=received/W and
                        (dst.sof='1')=(received=0) and (dst.eol='1')=(received mod W=W-1)
                        and (dst.eof='1')=(received=W*H-1) severity failure;
                    pixel:=dst.red(9 downto 2)&dst.green(9 downto 2)&dst.blue(9 downto 2);
                    found:=false;
                    for j in palette'range loop
                        if RANK_MODE then
                            expected:=unpack(pixel);
                            for x in 0 to 1 loop
                                for y in 0 to 1-x loop
                                    if expected(y)<expected(y+1) then
                                        lane:=expected(y);expected(y):=expected(y+1);expected(y+1):=lane;
                                    end if;
                                end loop;
                            end loop;
                            if pack(expected)=palette(j) then found:=true;exit;end if;
                        elsif pixel=palette(j) then found:=true;exit;end if;
                    end loop;
                    assert found report "Color not in committed palette" severity failure;
                    rendered(received):=pixel; received:=received+1;
                end if;
                cycles:=cycles+1;
            end loop;
            src<=CHANNEL_ZERO;
            file_open(output,G_OUTPUT & integer'image(frame_no) & ".bmp",write_mode);
            for i in header'range loop write(output,header(i)); end loop;
            for y in 0 to H-1 loop
                row := y;
                if not top_down then row := H-1-y; end if;
                for x in 0 to W-1 loop
                    pixel := rendered(row*W+x);
                    for ch in 0 to 2 loop
                        write(output,character'val(to_integer(unsigned(pixel(8*ch+7 downto 8*ch)))));
                    end loop;
                end loop;
                for pad in 1 to ROW_PAD loop write(output,character'val(0)); end loop;
            end loop;
            file_close(output);
            for j in 1 to K loop
                loop wait until rising_edge(clk);exit when bus_slot/=0;end loop;
                assert bus_slot=j severity failure;
                report "FRAME " & integer'image(frame_no) & " WRITE " & integer'image(j)
                       & " " & to_hstring(bus_color);
                palette(j):=bus_color;
            end loop;
        end loop;
        report "PASS three frames, complete palette writes and stalled raster";
        test_passed <= '1';
        wait for 0 ns;
        finish;
    end process;

    process begin
        wait for 10 ns * (W*H) * 32 + 1 ms*K;
        assert false report "Timeout waiting for captured/trained frame" severity failure;
    end process;
end architecture;
