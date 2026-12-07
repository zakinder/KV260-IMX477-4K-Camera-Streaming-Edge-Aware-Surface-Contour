--------------------------------------------------------------------------------------------
-- Filename      : vfp.vhd
-- Create Date   : 02092019 [02-09-2019]
-- Modified Date : 02052023 [02-05-2023]
-- Author        : Sakinder Ali
--------------------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity vfp_v1_0 is
    generic (
        revision_number           : std_logic_vector(31 downto 0) := x"02052023";
        C_vfpConfig_DATA_WIDTH    : integer    := 32;
        C_vfpConfig_ADDR_WIDTH    : integer    := 8;
        C_oVideo_TDATA_WIDTH      : integer    := 32;
        C_oVideo_START_COUNT      : integer    := 32;
        C_iVideo_TDATA_WIDTH      : integer    := 32;
        FRAME_PIXEL_DEPTH         : integer    := 10;
        FRAME_WIDTH               : natural    := 2048;
        FRAME_HEIGHT              : natural    := 1152);
    port (
        vfpconfig_aclk            : in std_logic;
        vfpconfig_aresetn         : in std_logic;
        vfpconfig_awaddr          : in std_logic_vector(C_vfpConfig_ADDR_WIDTH-1 downto 0);
        vfpconfig_awprot          : in std_logic_vector(2 downto 0);
        vfpconfig_awvalid         : in std_logic;
        vfpconfig_awready         : out std_logic;
        vfpconfig_wdata           : in std_logic_vector(C_vfpConfig_DATA_WIDTH-1 downto 0);
        vfpconfig_wstrb           : in std_logic_vector((C_vfpConfig_DATA_WIDTH/8)-1 downto 0);
        vfpconfig_wvalid          : in std_logic;
        vfpconfig_wready          : out std_logic;
        vfpconfig_bresp           : out std_logic_vector(1 downto 0);
        vfpconfig_bvalid          : out std_logic;
        vfpconfig_bready          : in std_logic;
        vfpconfig_araddr          : in std_logic_vector(C_vfpConfig_ADDR_WIDTH-1 downto 0);
        vfpconfig_arprot          : in std_logic_vector(2 downto 0);
        vfpconfig_arvalid         : in std_logic;
        vfpconfig_arready         : out std_logic;
        vfpconfig_rdata           : out std_logic_vector(C_vfpConfig_DATA_WIDTH-1 downto 0);
        vfpconfig_rresp           : out std_logic_vector(1 downto 0);
        vfpconfig_rvalid          : out std_logic;
        vfpconfig_rready          : in std_logic;
        ovideo_aclk               : in std_logic;
        ovideo_aresetn            : in std_logic;
        ovideo_tvalid             : out std_logic;
        ovideo_tkeep              : out std_logic_vector(2 downto 0);
        ovideo_tdata              : out std_logic_vector(23 downto 0);
        ovideo_tstrb              : out std_logic_vector(2 downto 0);
        ovideo_tlast              : out std_logic;
        ovideo_tready             : in std_logic;
        ovideo_tuser              : out std_logic;
        o1video_aclk              : in std_logic;
        o1video_aresetn           : in std_logic;
        o1video_tvalid            : out std_logic;
        o1video_tkeep             : out std_logic_vector(2 downto 0);
        o1video_tdata             : out std_logic_vector(23 downto 0);
        o1video_tstrb             : out std_logic_vector(2 downto 0);
        o1video_tlast             : out std_logic;
        o1video_tready            : in std_logic;
        o1video_tuser             : out std_logic;
        rgb_fr_plw_red            : out std_logic_vector(9 downto 0);
        rgb_fr_plw_gre            : out std_logic_vector(9 downto 0);
        rgb_fr_plw_blu            : out std_logic_vector(9 downto 0);
        rgb_fr_plw_sof            : out std_logic;
        rgb_fr_plw_eol            : out std_logic;
        rgb_fr_plw_eof            : out std_logic;
        rgb_fr_plw_val            : out std_logic;
        rgb_fr_plw_xcnt           : out std_logic_vector(15 downto 0);
        rgb_fr_plw_ycnt           : out std_logic_vector(15 downto 0);
        crd_x                     : out std_logic_vector(15 downto 0);
        crd_y                     : out std_logic_vector(15 downto 0);
        ivideo_aclk               : in std_logic;
        ivideo_aresetn            : in std_logic;
        ivideo_tready             : out std_logic;
        ivideo_tkeep              : in std_logic_vector(3 downto 0);  
        ivideo_tdata              : in std_logic_vector(C_iVideo_TDATA_WIDTH-1 downto 0);
        ivideo_tstrb              : in std_logic_vector((C_iVideo_TDATA_WIDTH/8)-1 downto 0);
        ivideo_tlast              : in std_logic;
        ivideo_tuser              : in std_logic; 
        ivideo_tvalid             : in std_logic;
        baseline_tdata            : in std_logic_vector(23 downto 0) := (others=>'0');
        baseline_tvalid           : in std_logic := '0';
        baseline_tready           : out std_logic;
        baseline_tuser            : in std_logic := '0';
        baseline_tlast            : in std_logic := '0';
        video2_aclk               : in std_logic;
        video2_aresetn            : in std_logic;
        video2_tready             : out std_logic;
        video2_tkeep              : in std_logic_vector(3 downto 0);  
        video2_tdata              : in std_logic_vector(C_iVideo_TDATA_WIDTH-1 downto 0);
        video2_tstrb              : in std_logic_vector((C_iVideo_TDATA_WIDTH/8)-1 downto 0);
        video2_tlast              : in std_logic;
        video2_tuser              : in std_logic; 
        video2_tvalid             : in std_logic);
end vfp_v1_0;
architecture arch_imp of vfp_v1_0 is
    constant fixed_dimensions : std_logic_vector(31 downto 0) :=
        std_logic_vector(to_unsigned(FRAME_HEIGHT,16) & to_unsigned(FRAME_WIDTH,16));
    signal dimensions, active_dimensions : std_logic_vector(31 downto 0) := fixed_dimensions;
    signal requested : std_logic := '0';
    signal aw_pending, w_pending, b_valid, r_valid : std_logic := '0';
    signal address_word : natural range 0 to 63;
    signal write_data : std_logic_vector(31 downto 0);
    signal write_strobe : std_logic_vector(3 downto 0);
    type frame_state is (seek_frame, pass_frame, align_baseline, correct_frame, drain_frame);
    signal state : frame_state := seek_frame;
    signal first_pass, bypass_beat, filtered, resetn : std_logic;
    signal core_rst, core_valid, core_ready, core_out_valid, core_out_ready : std_logic;
    signal core_sof, core_eol, pair_valid, markers_ok : std_logic;
    signal camera_x : natural range 0 to FRAME_WIDTH-1 := 0;
    signal camera_y, result_y : natural range 0 to FRAME_HEIGHT-1 := 0;
    signal core_rgb, pixels : std_logic_vector(29 downto 0);
    signal valid, ready, sof, eol : std_logic;
    signal rgb : std_logic_vector(23 downto 0);
    signal keep, strb : std_logic_vector(2 downto 0);
    signal start_of_frame, end_of_line, end_of_frame : std_logic;
    signal pending_rgb, pending_gbr : std_logic := '0';
    signal preview_eol, half_size_preview : std_logic;
    signal next_x, next_y, pixel_x, pixel_y, frame_height_latched : unsigned(15 downto 0);
begin
    -- The KV260 design connects the VFP control and video ports to pl_clk0.
    resetn <= ivideo_aresetn and ovideo_aresetn and o1video_aresetn;
    video2_tready <= video2_aresetn;
    -- Existing software can continue programming bypass geometry at 0x4C.
    -- 0x50 bit 0 explicitly requests the new paired-input filter at the next SOF.
    vfpconfig_awready <= vfpconfig_aresetn and not aw_pending and not b_valid;
    vfpconfig_wready  <= vfpconfig_aresetn and not w_pending and not b_valid;
    vfpconfig_arready <= vfpconfig_aresetn and not r_valid;
    vfpconfig_bvalid <= b_valid;
    vfpconfig_rvalid <= r_valid;
    vfpconfig_bresp <= "00";
    vfpconfig_rresp <= "00";
    mmio : process(vfpconfig_aclk)
        variable read_value : std_logic_vector(31 downto 0);
    begin
        if rising_edge(vfpconfig_aclk) then
            if vfpconfig_aresetn='0' then
                aw_pending<='0'; w_pending<='0'; b_valid<='0'; r_valid<='0';
                requested<='0'; dimensions<=fixed_dimensions;
                vfpconfig_rdata<=(others=>'0');
            else
                if aw_pending='0' and b_valid='0' and vfpconfig_awvalid='1' then
                    address_word<=to_integer(unsigned(vfpconfig_awaddr(7 downto 2))); aw_pending<='1';
                end if;
                if w_pending='0' and b_valid='0' and vfpconfig_wvalid='1' then
                    write_data<=vfpconfig_wdata(31 downto 0); write_strobe<=vfpconfig_wstrb(3 downto 0); w_pending<='1';
                end if;
                if b_valid='1' and vfpconfig_bready='1' then b_valid<='0'; end if;
                if aw_pending='1' and w_pending='1' then
                    if address_word=19 then
                        for i in 0 to 3 loop
                            if write_strobe(i)='1' then dimensions(8*i+7 downto 8*i)<=write_data(8*i+7 downto 8*i); end if;
                        end loop;
                    elsif address_word=20 and write_strobe(0)='1' then requested<=write_data(0); end if;
                    aw_pending<='0'; w_pending<='0'; b_valid<='1';
                end if;
                if r_valid='1' and vfpconfig_rready='1' then r_valid<='0'; end if;
                if r_valid='0' and vfpconfig_arvalid='1' then
                    read_value:=(others=>'0');
                    case to_integer(unsigned(vfpconfig_araddr(7 downto 2))) is
                        when 0 => read_value:=revision_number;
                        when 19 => read_value:=dimensions;
                        when 20 => read_value(0):=requested;
                        when others => null;
                    end case;
                    vfpconfig_rdata<=std_logic_vector(resize(unsigned(read_value),C_vfpConfig_DATA_WIDTH)); r_valid<='1';
                end if;
            end if;
        end if;
    end process;

    filtered <= '1' when state=correct_frame or state=drain_frame else '0';
    core_rst <= not resetn or not filtered;
    pair_valid <= ivideo_tvalid and baseline_tvalid;
    markers_ok <= '1' when ivideo_tuser=baseline_tuser and ivideo_tlast=baseline_tlast
                    and ((ivideo_tuser='1') = (camera_x=0 and camera_y=0))
                    and ((ivideo_tlast='1') = (camera_x=FRAME_WIDTH-1)) else '0';
    core_valid <= pair_valid and markers_ok when state=correct_frame else '0';
    core_out_ready <= ready and filtered;
    rev3 : entity work.correction_axis
        generic map (width=>FRAME_WIDTH, height=>FRAME_HEIGHT)
        port map (clk=>ivideo_aclk, rst=>core_rst,
                  s_valid=>core_valid, s_ready=>core_ready,
                  s_camera=>ivideo_tdata(29 downto 0), s_baseline=>baseline_tdata,
                  m_valid=>core_out_valid, m_ready=>core_out_ready,
                  m_sof=>core_sof, m_eol=>core_eol, m_rgb=>core_rgb);

    -- Hold a new camera SOF while its frame mode and its baseline SOF are selected.
    bypass_beat <= '1' when state=pass_frame and (first_pass='1' or ivideo_tuser='0') else '0';
    ivideo_tready <= '0' when resetn='0' else
                     not ivideo_tuser when state=seek_frame else
                     ready and bypass_beat when state=pass_frame else
                     baseline_tvalid and (core_ready or not markers_ok) when state=correct_frame else '0';
    baseline_tready <= '0' when resetn='0' else
                       ready and bypass_beat and ivideo_tvalid when state=pass_frame else
                       not baseline_tuser when state=align_baseline else
                       ivideo_tvalid and (core_ready or not markers_ok) when state=correct_frame else '0';
    pixels <= core_rgb when filtered='1' else ivideo_tdata(29 downto 0);
    sof <= core_sof when filtered='1' else ivideo_tuser;
    eol <= core_eol when filtered='1' else ivideo_tlast;
    valid <= core_out_valid when filtered='1' else ivideo_tvalid and bypass_beat;
    frame_control : process(ivideo_aclk)
    begin
        if rising_edge(ivideo_aclk) then
            if resetn='0' then
                state<=seek_frame; first_pass<='0'; camera_x<=0; camera_y<=0; result_y<=0;
                active_dimensions<=fixed_dimensions;
            else
                if filtered='1' and core_out_valid='1' and ready='1' and core_eol='1' then
                    if result_y=FRAME_HEIGHT-1 then result_y<=0; state<=seek_frame;
                    else result_y<=result_y+1; end if;
                end if;
                case state is
                    when seek_frame =>
                        if ivideo_tvalid='1' and ivideo_tuser='1' then
                            active_dimensions<=dimensions; camera_x<=0; camera_y<=0; result_y<=0;
                            if requested='1' and dimensions=fixed_dimensions then state<=align_baseline;
                            else first_pass<='1'; state<=pass_frame; end if;
                        end if;
                    when pass_frame =>
                        if ivideo_tvalid='1' then
                            if bypass_beat='0' then state<=seek_frame;
                            elsif ready='1' then first_pass<='0'; end if;
                        end if;
                    when align_baseline =>
                        if baseline_tvalid='1' and baseline_tuser='1' then state<=correct_frame; end if;
                    when correct_frame =>
                        if pair_valid='1' then
                            if markers_ok='0' then state<=seek_frame;
                            elsif core_ready='1' then
                                if camera_x=FRAME_WIDTH-1 then
                                    camera_x<=0;
                                    if camera_y=FRAME_HEIGHT-1 then camera_y<=0; state<=drain_frame;
                                    else camera_y<=camera_y+1; end if;
                                else camera_x<=camera_x+1; end if;
                            end if;
                        end if;
                    when drain_frame => null;
                end case;
            end if;
        end if;
    end process;

    -- Each VDMA consumes the registered beat once, even when TREADY differs.
    ready <= resetn and (not pending_rgb or ovideo_tready)
                    and (not pending_gbr or o1video_tready);

    distribute : process (ivideo_aclk)
        variable geometry : std_logic_vector(31 downto 0);
        variable half_size : std_logic;
        variable x, y, height : unsigned(15 downto 0);
    begin
        if rising_edge(ivideo_aclk) then
            if resetn = '0' then
                pending_rgb <= '0';
                pending_gbr <= '0';
                half_size_preview <= '0';
                next_x <= (others => '0');
                next_y <= (others => '0');
                frame_height_latched <= (others => '0');
            else
                if ovideo_tready = '1' then pending_rgb <= '0'; end if;
                if o1video_tready = '1' then pending_gbr <= '0'; end if;
                if valid = '1' and ready = '1' then
                    pending_rgb <= '1';
                    pending_gbr <= '1';
                    rgb <= pixels(29 downto 22) & pixels(19 downto 12) & pixels(9 downto 2);
                    start_of_frame <= sof;
                    end_of_line <= eol;
                    if filtered = '1' then
                        keep <= "111";
                        strb <= "111";
                    else
                        keep <= ivideo_tkeep(2 downto 0);
                        strb <= ivideo_tstrb(2 downto 0);
                    end if;
                    preview_eol <= eol;
                    half_size := half_size_preview;
                    x := next_x;
                    y := next_y;
                    height := frame_height_latched;
                    if sof = '1' then
                        x := (others => '0');
                        y := (others => '0');
                        geometry := active_dimensions;
                        height := unsigned(geometry(31 downto 16));
                        half_size := '0';
                        if geometry = x"08700F00" then -- 3840 x 2160
                            half_size := '1';
                        end if;
                        half_size_preview <= half_size;
                        frame_height_latched <= height;
                    end if;
                    -- VDMA1 has a 1920 x 1080 frame store in the 4K build.
                    if half_size = '1' then
                        pending_gbr <= not (x(0) or y(0));
                        if x = 3838 then preview_eol <= '1'; end if;
                    end if;
                    pixel_x <= x;
                    pixel_y <= y;
                    end_of_frame <= '0';
                    if eol = '1' then
                        next_x <= (others => '0');
                        next_y <= y + 1;
                        if y + 1 = height then end_of_frame <= '1'; end if;
                    else
                        next_x <= x + 1;
                        next_y <= y;
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- Main VDMA/DisplayPort uses AXI video R:B:G. Preview DDR is BMP B,G,R.
    ovideo_tdata <= rgb(23 downto 16) & rgb(7 downto 0) & rgb(15 downto 8);
    o1video_tdata <= rgb;
    ovideo_tvalid <= pending_rgb;
    o1video_tvalid <= pending_gbr;
    ovideo_tuser <= start_of_frame;
    o1video_tuser <= start_of_frame;
    ovideo_tlast <= end_of_line;
    o1video_tlast <= preview_eol;
    ovideo_tkeep <= keep;
    o1video_tkeep <= keep;
    ovideo_tstrb <= strb;
    o1video_tstrb <= strb;

    rgb_fr_plw_red <= "00" & rgb(23 downto 16);
    rgb_fr_plw_gre <= "00" & rgb(15 downto 8);
    rgb_fr_plw_blu <= "00" & rgb(7 downto 0);
    rgb_fr_plw_val <= pending_rgb and ovideo_tready;
    rgb_fr_plw_sof <= start_of_frame and pending_rgb and ovideo_tready;
    rgb_fr_plw_eol <= end_of_line and pending_rgb and ovideo_tready;
    rgb_fr_plw_eof <= end_of_frame and pending_rgb and ovideo_tready;
    rgb_fr_plw_xcnt <= std_logic_vector(pixel_x);
    rgb_fr_plw_ycnt <= std_logic_vector(pixel_y);
    crd_x <= std_logic_vector(pixel_x);
    crd_y <= std_logic_vector(pixel_y);
end arch_imp;
