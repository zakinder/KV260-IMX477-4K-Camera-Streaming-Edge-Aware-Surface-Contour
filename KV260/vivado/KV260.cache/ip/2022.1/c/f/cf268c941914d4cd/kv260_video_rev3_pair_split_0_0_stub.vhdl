-- Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
-- --------------------------------------------------------------------------------
-- Tool Version: Vivado v.2022.1 (win64) Build 3526262 Mon Apr 18 15:48:16 MDT 2022
-- Date        : Mon Dec  7 13:26:00 2026
-- Host        : LAPTOP-I3ECBFK4 running 64-bit major release  (build 9200)
-- Command     : write_vhdl -force -mode synth_stub -rename_top decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix -prefix
--               decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix_ kv260_video_rev3_pair_split_0_0_stub.vhdl
-- Design      : kv260_video_rev3_pair_split_0_0
-- Purpose     : Stub declaration of top-level module interface
-- Device      : xck26-sfvc784-2LV-c
-- --------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix is
  Port ( 
    aclk : in STD_LOGIC;
    aresetn : in STD_LOGIC;
    s_axis_tdata : in STD_LOGIC_VECTOR ( 63 downto 0 );
    s_axis_tuser : in STD_LOGIC;
    s_axis_tlast : in STD_LOGIC;
    s_axis_tvalid : in STD_LOGIC;
    s_axis_tready : out STD_LOGIC;
    camera_tdata : out STD_LOGIC_VECTOR ( 31 downto 0 );
    camera_tkeep : out STD_LOGIC_VECTOR ( 3 downto 0 );
    camera_tstrb : out STD_LOGIC_VECTOR ( 3 downto 0 );
    camera_tuser : out STD_LOGIC;
    camera_tlast : out STD_LOGIC;
    camera_tvalid : out STD_LOGIC;
    camera_tready : in STD_LOGIC;
    baseline_tdata : out STD_LOGIC_VECTOR ( 23 downto 0 );
    baseline_tuser : out STD_LOGIC;
    baseline_tlast : out STD_LOGIC;
    baseline_tvalid : out STD_LOGIC;
    baseline_tready : in STD_LOGIC
  );

end decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix;

architecture stub of decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix is
attribute syn_black_box : boolean;
attribute black_box_pad_pin : string;
attribute syn_black_box of stub : architecture is true;
attribute black_box_pad_pin of stub : architecture is "aclk,aresetn,s_axis_tdata[63:0],s_axis_tuser,s_axis_tlast,s_axis_tvalid,s_axis_tready,camera_tdata[31:0],camera_tkeep[3:0],camera_tstrb[3:0],camera_tuser,camera_tlast,camera_tvalid,camera_tready,baseline_tdata[23:0],baseline_tuser,baseline_tlast,baseline_tvalid,baseline_tready";
attribute x_core_info : string;
attribute x_core_info of stub : architecture is "rev3_pair_split,Vivado 2022.1";
begin
end;
