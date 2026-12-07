library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity rev3_vfp_tb is
end;
architecture test of rev3_vfp_tb is
    signal clk, rst_n, aw, wv, ar, sv, ss, sl : std_logic := '0';
    signal awr, wr, bv, arr, rv, sr : std_logic;
    signal addr : std_logic_vector(7 downto 0);
    signal wd, rd, sd : std_logic_vector(31 downto 0);
    type rgb_pair is array (0 to 1) of std_logic_vector(23 downto 0);
    type mask_pair is array (0 to 1) of std_logic_vector(2 downto 0);
    signal data : rgb_pair;
    signal keep, strb : mask_pair;
    signal valid, ready, sof, eol, complete : std_logic_vector(0 to 1) := "00";
    type image is array(0 to 14) of std_logic_vector(23 downto 0);
    signal bs,bl,bv_in,br_in:std_logic:='0';
    signal bd:std_logic_vector(23 downto 0):=(others=>'0');
    signal eof,monitor_valid:std_logic;
    signal px,py:std_logic_vector(15 downto 0);
    signal frame_no:natural:=0;
    constant camera : image := (x"4f0b29", x"5a3478", x"655dc7", x"708616", x"7baf65", x"785a34", x"838383", x"8eacd2", x"99d521", x"a4fe70", x"a1a93f", x"acd28e", x"b7fbdd", x"c2242c", x"cd4d7b");
    constant baseline : image := (x"974917", x"e060ae", x"297745", x"728edc", x"bba573", x"aee060", x"f7f7f7", x"400e8e", x"892525", x"d23cbc", x"c577a9", x"0e8e40", x"57a5d7", x"a0bc6e", x"e9d305");
    constant gold : image := (x"9d8f5d", x"978e84", x"628688", x"9c9791", x"989a69", x"9d9a7d", x"b3b1af", x"522089", x"85874f", x"929465", x"9d947d", x"20904f", x"97998b", x"a19178", x"a38e4b");
begin
    clk <= not clk after 5 ns when complete /= "11" else '0';
    dut : entity work.vfp_v1_0 generic map(FRAME_WIDTH=>5, FRAME_HEIGHT=>3) port map (
        vfpconfig_aclk=>clk, vfpconfig_aresetn=>rst_n,
        vfpconfig_awaddr=>addr, vfpconfig_awprot=>"000", vfpconfig_awvalid=>aw, vfpconfig_awready=>awr,
        vfpconfig_wdata=>wd, vfpconfig_wstrb=>"1111", vfpconfig_wvalid=>wv, vfpconfig_wready=>wr,
        vfpconfig_bresp=>open, vfpconfig_bvalid=>bv, vfpconfig_bready=>'1',
        vfpconfig_araddr=>addr, vfpconfig_arprot=>"000", vfpconfig_arvalid=>ar, vfpconfig_arready=>arr,
        vfpconfig_rdata=>rd, vfpconfig_rresp=>open, vfpconfig_rvalid=>rv, vfpconfig_rready=>'1',
        ivideo_aclk=>clk, ivideo_aresetn=>rst_n, ivideo_tready=>sr, ivideo_tkeep=>"1101",
        ivideo_tstrb=>"1001", ivideo_tdata=>sd, ivideo_tuser=>ss, ivideo_tlast=>sl, ivideo_tvalid=>sv,
        baseline_tvalid=>bv_in,baseline_tready=>br_in,baseline_tuser=>bs,baseline_tlast=>bl,baseline_tdata=>bd,
        video2_aclk=>clk, video2_aresetn=>rst_n, video2_tready=>open, video2_tkeep=>"1111",
        video2_tstrb=>"1111", video2_tdata=>(others=>'0'), video2_tuser=>'0', video2_tlast=>'0', video2_tvalid=>'0',
        ovideo_aclk=>clk, ovideo_aresetn=>rst_n, ovideo_tready=>ready(0), ovideo_tkeep=>keep(0),
        ovideo_tstrb=>strb(0), ovideo_tdata=>data(0), ovideo_tuser=>sof(0), ovideo_tlast=>eol(0), ovideo_tvalid=>valid(0),
        o1video_aclk=>clk, o1video_aresetn=>rst_n, o1video_tready=>ready(1), o1video_tkeep=>keep(1),
        o1video_tstrb=>strb(1), o1video_tdata=>data(1), o1video_tuser=>sof(1), o1video_tlast=>eol(1), o1video_tvalid=>valid(1),
        rgb_fr_plw_red=>open, rgb_fr_plw_gre=>open, rgb_fr_plw_blu=>open, rgb_fr_plw_val=>monitor_valid,
        rgb_fr_plw_sof=>open, rgb_fr_plw_eol=>open, rgb_fr_plw_eof=>eof, rgb_fr_plw_xcnt=>open,
        rgb_fr_plw_ycnt=>open, crd_x=>px, crd_y=>py);
    drive : process
        procedure tick is begin wait until rising_edge(clk); end;
        procedure write_control(value : natural) is
        begin
            -- Address and data arrive on different clocks.
            addr<=x"50"; aw<='1';
            loop tick; exit when awr='1'; end loop; aw<='0'; tick;
            wd<=std_logic_vector(to_unsigned(value,32)); wv<='1';
            loop tick; exit when wr='1'; end loop; wv<='0';
            loop tick; exit when bv='1'; end loop;
            ar<='1'; loop tick; exit when arr='1'; end loop; ar<='0';
            loop tick; exit when rv='1'; end loop;
            assert unsigned(rd)=value report "AXI control readback" severity failure;
        end;
    begin
        tick;tick;rst_n<='1';tick;
        for frame in 0 to 2 loop
            frame_no<=frame;
            if frame=1 then write_control(1); end if;
            for i in camera'range loop
                -- A mid-frame disable applies to the following frame.
                if frame=1 and i=7 then sv<='0'; write_control(0); end if;
                sd<="00" & camera(i)(23 downto 16) & "00" & camera(i)(15 downto 8) & "00" & camera(i)(7 downto 0) & "00";
                sv<='1'; ss<='0';sl<='0';
                if i=0 then ss<='1'; end if;
                if i mod 5=4 then sl<='1'; end if;
                loop tick;exit when sr='1';end loop;
            end loop;
            sv<='0';
        end loop;
        wait;
    end process;

    drive_baseline : process
    begin
        wait until frame_no=1;
        for delay in 1 to 20 loop wait until rising_edge(clk);end loop;
        -- A trailing pixel before the first baseline SOF must be discarded.
        bv_in<='1';bs<='0';bl<='1';
        loop wait until rising_edge(clk);exit when br_in='1';end loop;
        for i in baseline'range loop
            if i mod 3=1 then bv_in<='0'; wait until rising_edge(clk);end if;
            bv_in<='1';bd<=baseline(i);bs<='0';bl<='0';
            if i=0 then bs<='1';end if;
            if i mod 5=4 then bl<='1';end if;
            loop wait until rising_edge(clk);exit when br_in='1';end loop;
        end loop;
        bv_in<='0';wait;
    end process;

    sinks : for stream in 0 to 1 generate
        process
            variable n,cycle:natural:=0;
            variable value,stalled_rgb:std_logic_vector(23 downto 0);
            variable sidebands:std_logic_vector(7 downto 0);
            variable stalled:boolean:=false;
        begin
            wait until rising_edge(clk);
            if stalled then
                assert valid(stream)='1' and data(stream)=stalled_rgb and
                       (sof(stream) & eol(stream) & keep(stream) & strb(stream))=sidebands
                    report "Output changed under backpressure" severity failure;
            end if;
            stalled:=valid(stream)='1' and ready(stream)='0';
            stalled_rgb:=data(stream);sidebands:=sof(stream) & eol(stream) & keep(stream) & strb(stream);
            if valid(stream)='1' and ready(stream)='1' then
                assert n<45 report "Extra output beat" severity failure;
                if n/15=1 then value:=gold(n mod 15);
                    assert keep(stream)="111" and strb(stream)="111" severity failure;
                else value:=camera(n mod 15);
                    assert keep(stream)="101" and strb(stream)="001" severity failure;
                end if;
                if stream=0 then value:=value(23 downto 16)&value(7 downto 0)&value(15 downto 8);end if;
                assert data(stream)=value report "Output color at beat "&integer'image(n) severity failure;
                assert (sof(stream)='1')=(n mod 15=0) and (eol(stream)='1')=(n mod 5=4)
                    report "Output frame markers" severity failure;
                if stream=0 then
                    assert monitor_valid='1' and (eof='1')=(n mod 15=14) and
                           unsigned(px)=n mod 5 and unsigned(py)=(n mod 15)/5 severity failure;
                end if;
                n:=n+1;if n=45 then complete(stream)<='1';end if;
            end if;
            cycle:=cycle+1;
            if (cycle+stream*3) mod (7+stream)<3 then ready(stream)<='0';else ready(stream)<='1';end if;
            assert cycle<400000 report "VFP timeout" severity failure;
        end process;
    end generate;
    process begin wait until complete="11";report "PASS: Rev3 model pixels, two bypass frames, AXI reads/writes and independent VDMA stalls";wait;end process;
end architecture;
