library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity rev3_boot_tb is
    generic(width:positive:=8; height:positive:=8; path:string:="rev3_boot8.bin");
end;
architecture test of rev3_boot_tb is
    signal clk, rst_n, aw, wv, ar, sv, ss, sl : std_logic := '0';
    signal awr, wr, bv, arr, rv, sr : std_logic;
    signal addr : std_logic_vector(7 downto 0);
    signal wd, rd, sd : std_logic_vector(31 downto 0);
    type rgb_pair is array (0 to 1) of std_logic_vector(23 downto 0);
    type mask_pair is array (0 to 1) of std_logic_vector(2 downto 0);
    signal data : rgb_pair;
    signal keep, strb : mask_pair;
    signal valid, ready, sof, eol, complete : std_logic_vector(0 to 1) := "00";
    signal bs,bl,bv_in,br_in:std_logic:='0';
    signal bd:std_logic_vector(23 downto 0):=(others=>'0');
    signal eof,monitor_valid:std_logic;
    signal px,py:std_logic_vector(15 downto 0);
    signal packed:std_logic_vector(63 downto 0);
    signal pv,pr,ps,pl:std_logic:='0';
    type bytes is file of character;
    procedure get_word(file f:bytes; variable value:out std_logic_vector(31 downto 0)) is
      variable c:character;
    begin
      for i in 0 to 3 loop
        read(f,c);value(8*i+7 downto 8*i):=std_logic_vector(to_unsigned(character'pos(c),8));
      end loop;
    end;
begin
    clk <= not clk after 5 ns when complete /= "11" else '0';
    dut : entity work.vfp_v1_0 generic map(FRAME_WIDTH=>width, FRAME_HEIGHT=>height) port map (
        vfpconfig_aclk=>clk, vfpconfig_aresetn=>rst_n,
        vfpconfig_awaddr=>addr, vfpconfig_awprot=>"000", vfpconfig_awvalid=>aw, vfpconfig_awready=>awr,
        vfpconfig_wdata=>wd, vfpconfig_wstrb=>"1111", vfpconfig_wvalid=>wv, vfpconfig_wready=>wr,
        vfpconfig_bresp=>open, vfpconfig_bvalid=>bv, vfpconfig_bready=>'1',
        vfpconfig_araddr=>addr, vfpconfig_arprot=>"000", vfpconfig_arvalid=>ar, vfpconfig_arready=>arr,
        vfpconfig_rdata=>rd, vfpconfig_rresp=>open, vfpconfig_rvalid=>rv, vfpconfig_rready=>'1',
        ivideo_aclk=>clk, ivideo_aresetn=>rst_n, ivideo_tready=>sr, ivideo_tkeep=>"1111",
        ivideo_tstrb=>"1111", ivideo_tdata=>sd, ivideo_tuser=>ss, ivideo_tlast=>sl, ivideo_tvalid=>sv,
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

    split: entity work.rev3_pair_split port map(clk,rst_n,packed,ps,pl,pv,pr,
        sd,open,open,ss,sl,sv,sr,bd,bs,bl,bv_in,br_in);
    drive:process
        file f:bytes open read_mode is path;
        variable camera,base,gold:std_logic_vector(31 downto 0);
        procedure tick is begin wait until rising_edge(clk);end;
        procedure write_register(offset:natural; value:natural) is
        begin
            addr<=std_logic_vector(to_unsigned(offset,8));
            wd<=std_logic_vector(to_unsigned(value,32));
            aw<='1';wv<='1';tick;
            assert awr='1' and wr='1' severity failure;
            aw<='0';wv<='0';
            loop tick;exit when bv='1';end loop;
        end;
    begin
        tick;tick;rst_n<='1';tick;
        write_register(16#4c#,height*65536+width);
        write_register(16#50#,1);
        for y in 0 to height-1 loop
            for x in 0 to width-1 loop
                get_word(f,camera);get_word(f,base);get_word(f,gold);
                packed<=base & camera;pv<='1';
                ps<='1' when x=0 and y=0 else '0';
                pl<='1' when x=width-1 else '0';
                loop tick;exit when pr='1';end loop;
            end loop;
        end loop;
        pv<='0';assert endfile(f) severity failure;wait;
    end process;
    sinks:for n in 0 to 1 generate
        process
            file f:bytes open read_mode is path;
            variable camera,base,gold:std_logic_vector(31 downto 0);
            variable rgb:std_logic_vector(23 downto 0);
            variable count,cycle:natural:=0;
        begin
            wait until rising_edge(clk);
            if valid(n)='1' and ready(n)='1' then
                get_word(f,camera);get_word(f,base);get_word(f,gold);
                rgb:=gold(29 downto 22)&gold(19 downto 12)&gold(9 downto 2);
                if n=0 then rgb:=rgb(23 downto 16)&rgb(7 downto 0)&rgb(15 downto 8);end if;
                assert data(n)=rgb report "Filtered output mismatch at "&integer'image(count) severity failure;
                assert (sof(n)='1')=(count=0) and (eol(n)='1')=(count mod width=width-1) severity failure;
                count:=count+1;
                if count=width*height then
                    assert endfile(f) severity failure;
                    report "PASS filtered stream "&integer'image(n)&" pixels="&integer'image(count);
                    complete(n)<='1';wait;
                end if;
            end if;
            cycle:=cycle+1;
            if (cycle/6000)>(width*height+17) then assert false report "timeout" severity failure;end if;
            ready(n)<='0' when (cycle+n) mod 11<2 else '1';
        end process;
    end generate;
end architecture;
