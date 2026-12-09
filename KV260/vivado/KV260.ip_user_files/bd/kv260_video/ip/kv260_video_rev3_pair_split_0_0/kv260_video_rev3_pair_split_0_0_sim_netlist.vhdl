-- Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
-- --------------------------------------------------------------------------------
-- Tool Version: Vivado v.2022.1 (win64) Build 3526262 Mon Apr 18 15:48:16 MDT 2022
-- Date        : Mon Dec  7 13:26:01 2026
-- Host        : LAPTOP-I3ECBFK4 running 64-bit major release  (build 9200)
-- Command     : write_vhdl -force -mode funcsim
--               r:/KV260/vivado/KV260.gen/sources_1/bd/kv260_video/ip/kv260_video_rev3_pair_split_0_0/kv260_video_rev3_pair_split_0_0_sim_netlist.vhdl
-- Design      : kv260_video_rev3_pair_split_0_0
-- Purpose     : This VHDL netlist is a functional simulation representation of the design and should not be modified or
--               synthesized. This netlist cannot be used for SDF annotated simulation.
-- Device      : xck26-sfvc784-2LV-c
-- --------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
library UNISIM;
use UNISIM.VCOMPONENTS.ALL;
entity kv260_video_rev3_pair_split_0_0_rev3_pair_split is
  port (
    Q : out STD_LOGIC_VECTOR ( 55 downto 0 );
    baseline_tuser : out STD_LOGIC;
    baseline_tlast : out STD_LOGIC;
    camera_valid_reg_0 : out STD_LOGIC;
    baseline_valid_reg_0 : out STD_LOGIC;
    s_axis_tready : out STD_LOGIC;
    s_axis_tdata : in STD_LOGIC_VECTOR ( 55 downto 0 );
    aclk : in STD_LOGIC;
    s_axis_tuser : in STD_LOGIC;
    s_axis_tlast : in STD_LOGIC;
    aresetn : in STD_LOGIC;
    s_axis_tvalid : in STD_LOGIC;
    camera_tready : in STD_LOGIC;
    baseline_tready : in STD_LOGIC
  );
  attribute ORIG_REF_NAME : string;
  attribute ORIG_REF_NAME of kv260_video_rev3_pair_split_0_0_rev3_pair_split : entity is "rev3_pair_split";
end kv260_video_rev3_pair_split_0_0_rev3_pair_split;

architecture STRUCTURE of kv260_video_rev3_pair_split_0_0_rev3_pair_split is
  signal baseline_valid_i_1_n_0 : STD_LOGIC;
  signal \^baseline_valid_reg_0\ : STD_LOGIC;
  signal camera_valid_i_2_n_0 : STD_LOGIC;
  signal \^camera_valid_reg_0\ : STD_LOGIC;
  signal p_0_in : STD_LOGIC;
  signal payload : STD_LOGIC;
  attribute SOFT_HLUTNM : string;
  attribute SOFT_HLUTNM of baseline_valid_i_1 : label is "soft_lutpair0";
  attribute x_interface_info : string;
  attribute x_interface_info of baseline_valid_reg : label is "xilinx.com:interface:axis:1.0 baseline TVALID";
  attribute SOFT_HLUTNM of camera_valid_i_2 : label is "soft_lutpair0";
  attribute x_interface_info of camera_valid_reg : label is "xilinx.com:interface:axis:1.0 camera TVALID";
  attribute x_interface_info of eol_reg : label is "xilinx.com:interface:axis:1.0 baseline TLAST";
  attribute x_interface_info of \payload_reg[0]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[10]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[11]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[12]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[13]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[14]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[15]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[16]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[17]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[18]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[19]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[1]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[20]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[21]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[22]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[23]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[24]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[25]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[26]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[27]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[28]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[29]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[2]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[30]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[31]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[32]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[33]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[34]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[35]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[36]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[37]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[38]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[39]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[3]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[40]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[41]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[42]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[43]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[44]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[45]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[46]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[47]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[48]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[49]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[4]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[50]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[51]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[52]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[53]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[54]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[55]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[5]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[6]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[7]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[8]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of \payload_reg[9]\ : label is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_info of sof_reg : label is "xilinx.com:interface:axis:1.0 baseline TUSER";
begin
  baseline_valid_reg_0 <= \^baseline_valid_reg_0\;
  camera_valid_reg_0 <= \^camera_valid_reg_0\;
baseline_valid_i_1: unisim.vcomponents.LUT5
    generic map(
      INIT => X"A0AAECEE"
    )
        port map (
      I0 => s_axis_tvalid,
      I1 => \^baseline_valid_reg_0\,
      I2 => camera_tready,
      I3 => \^camera_valid_reg_0\,
      I4 => baseline_tready,
      O => baseline_valid_i_1_n_0
    );
baseline_valid_reg: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => '1',
      D => baseline_valid_i_1_n_0,
      Q => \^baseline_valid_reg_0\,
      R => p_0_in
    );
camera_valid_i_1: unisim.vcomponents.LUT1
    generic map(
      INIT => X"1"
    )
        port map (
      I0 => aresetn,
      O => p_0_in
    );
camera_valid_i_2: unisim.vcomponents.LUT5
    generic map(
      INIT => X"8A8AFF8A"
    )
        port map (
      I0 => s_axis_tvalid,
      I1 => baseline_tready,
      I2 => \^baseline_valid_reg_0\,
      I3 => \^camera_valid_reg_0\,
      I4 => camera_tready,
      O => camera_valid_i_2_n_0
    );
camera_valid_reg: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => '1',
      D => camera_valid_i_2_n_0,
      Q => \^camera_valid_reg_0\,
      R => p_0_in
    );
eol_reg: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tlast,
      Q => baseline_tlast,
      R => '0'
    );
\payload[31]_i_1\: unisim.vcomponents.LUT6
    generic map(
      INIT => X"8808880800008808"
    )
        port map (
      I0 => aresetn,
      I1 => s_axis_tvalid,
      I2 => \^camera_valid_reg_0\,
      I3 => camera_tready,
      I4 => \^baseline_valid_reg_0\,
      I5 => baseline_tready,
      O => payload
    );
\payload_reg[0]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(0),
      Q => Q(0),
      R => '0'
    );
\payload_reg[10]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(10),
      Q => Q(10),
      R => '0'
    );
\payload_reg[11]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(11),
      Q => Q(11),
      R => '0'
    );
\payload_reg[12]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(12),
      Q => Q(12),
      R => '0'
    );
\payload_reg[13]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(13),
      Q => Q(13),
      R => '0'
    );
\payload_reg[14]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(14),
      Q => Q(14),
      R => '0'
    );
\payload_reg[15]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(15),
      Q => Q(15),
      R => '0'
    );
\payload_reg[16]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(16),
      Q => Q(16),
      R => '0'
    );
\payload_reg[17]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(17),
      Q => Q(17),
      R => '0'
    );
\payload_reg[18]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(18),
      Q => Q(18),
      R => '0'
    );
\payload_reg[19]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(19),
      Q => Q(19),
      R => '0'
    );
\payload_reg[1]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(1),
      Q => Q(1),
      R => '0'
    );
\payload_reg[20]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(20),
      Q => Q(20),
      R => '0'
    );
\payload_reg[21]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(21),
      Q => Q(21),
      R => '0'
    );
\payload_reg[22]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(22),
      Q => Q(22),
      R => '0'
    );
\payload_reg[23]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(23),
      Q => Q(23),
      R => '0'
    );
\payload_reg[24]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(24),
      Q => Q(24),
      R => '0'
    );
\payload_reg[25]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(25),
      Q => Q(25),
      R => '0'
    );
\payload_reg[26]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(26),
      Q => Q(26),
      R => '0'
    );
\payload_reg[27]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(27),
      Q => Q(27),
      R => '0'
    );
\payload_reg[28]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(28),
      Q => Q(28),
      R => '0'
    );
\payload_reg[29]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(29),
      Q => Q(29),
      R => '0'
    );
\payload_reg[2]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(2),
      Q => Q(2),
      R => '0'
    );
\payload_reg[30]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(30),
      Q => Q(30),
      R => '0'
    );
\payload_reg[31]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(31),
      Q => Q(31),
      R => '0'
    );
\payload_reg[32]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(32),
      Q => Q(32),
      R => '0'
    );
\payload_reg[33]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(33),
      Q => Q(33),
      R => '0'
    );
\payload_reg[34]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(34),
      Q => Q(34),
      R => '0'
    );
\payload_reg[35]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(35),
      Q => Q(35),
      R => '0'
    );
\payload_reg[36]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(36),
      Q => Q(36),
      R => '0'
    );
\payload_reg[37]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(37),
      Q => Q(37),
      R => '0'
    );
\payload_reg[38]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(38),
      Q => Q(38),
      R => '0'
    );
\payload_reg[39]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(39),
      Q => Q(39),
      R => '0'
    );
\payload_reg[3]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(3),
      Q => Q(3),
      R => '0'
    );
\payload_reg[40]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(40),
      Q => Q(40),
      R => '0'
    );
\payload_reg[41]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(41),
      Q => Q(41),
      R => '0'
    );
\payload_reg[42]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(42),
      Q => Q(42),
      R => '0'
    );
\payload_reg[43]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(43),
      Q => Q(43),
      R => '0'
    );
\payload_reg[44]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(44),
      Q => Q(44),
      R => '0'
    );
\payload_reg[45]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(45),
      Q => Q(45),
      R => '0'
    );
\payload_reg[46]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(46),
      Q => Q(46),
      R => '0'
    );
\payload_reg[47]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(47),
      Q => Q(47),
      R => '0'
    );
\payload_reg[48]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(48),
      Q => Q(48),
      R => '0'
    );
\payload_reg[49]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(49),
      Q => Q(49),
      R => '0'
    );
\payload_reg[4]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(4),
      Q => Q(4),
      R => '0'
    );
\payload_reg[50]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(50),
      Q => Q(50),
      R => '0'
    );
\payload_reg[51]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(51),
      Q => Q(51),
      R => '0'
    );
\payload_reg[52]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(52),
      Q => Q(52),
      R => '0'
    );
\payload_reg[53]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(53),
      Q => Q(53),
      R => '0'
    );
\payload_reg[54]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(54),
      Q => Q(54),
      R => '0'
    );
\payload_reg[55]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(55),
      Q => Q(55),
      R => '0'
    );
\payload_reg[5]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(5),
      Q => Q(5),
      R => '0'
    );
\payload_reg[6]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(6),
      Q => Q(6),
      R => '0'
    );
\payload_reg[7]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(7),
      Q => Q(7),
      R => '0'
    );
\payload_reg[8]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(8),
      Q => Q(8),
      R => '0'
    );
\payload_reg[9]\: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tdata(9),
      Q => Q(9),
      R => '0'
    );
s_axis_tready_INST_0: unisim.vcomponents.LUT5
    generic map(
      INIT => X"8A008A8A"
    )
        port map (
      I0 => aresetn,
      I1 => baseline_tready,
      I2 => \^baseline_valid_reg_0\,
      I3 => camera_tready,
      I4 => \^camera_valid_reg_0\,
      O => s_axis_tready
    );
sof_reg: unisim.vcomponents.FDRE
     port map (
      C => aclk,
      CE => payload,
      D => s_axis_tuser,
      Q => baseline_tuser,
      R => '0'
    );
end STRUCTURE;
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
library UNISIM;
use UNISIM.VCOMPONENTS.ALL;
entity kv260_video_rev3_pair_split_0_0 is
  port (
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
  attribute NotValidForBitStream : boolean;
  attribute NotValidForBitStream of kv260_video_rev3_pair_split_0_0 : entity is true;
  attribute CHECK_LICENSE_TYPE : string;
  attribute CHECK_LICENSE_TYPE of kv260_video_rev3_pair_split_0_0 : entity is "kv260_video_rev3_pair_split_0_0,rev3_pair_split,{}";
  attribute downgradeipidentifiedwarnings : string;
  attribute downgradeipidentifiedwarnings of kv260_video_rev3_pair_split_0_0 : entity is "yes";
  attribute ip_definition_source : string;
  attribute ip_definition_source of kv260_video_rev3_pair_split_0_0 : entity is "module_ref";
  attribute x_core_info : string;
  attribute x_core_info of kv260_video_rev3_pair_split_0_0 : entity is "rev3_pair_split,Vivado 2022.1";
end kv260_video_rev3_pair_split_0_0;

architecture STRUCTURE of kv260_video_rev3_pair_split_0_0 is
  signal \<const1>\ : STD_LOGIC;
  signal \^baseline_tlast\ : STD_LOGIC;
  signal \^baseline_tuser\ : STD_LOGIC;
  attribute x_interface_info : string;
  attribute x_interface_info of aclk : signal is "xilinx.com:signal:clock:1.0 aclk CLK";
  attribute x_interface_parameter : string;
  attribute x_interface_parameter of aclk : signal is "XIL_INTERFACENAME aclk, ASSOCIATED_BUSIF baseline:camera:s_axis, ASSOCIATED_RESET aresetn, FREQ_HZ 299997000, FREQ_TOLERANCE_HZ 0, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, INSERT_VIP 0";
  attribute x_interface_info of aresetn : signal is "xilinx.com:signal:reset:1.0 aresetn RST";
  attribute x_interface_parameter of aresetn : signal is "XIL_INTERFACENAME aresetn, POLARITY ACTIVE_LOW, INSERT_VIP 0";
  attribute x_interface_info of baseline_tlast : signal is "xilinx.com:interface:axis:1.0 baseline TLAST";
  attribute x_interface_info of baseline_tready : signal is "xilinx.com:interface:axis:1.0 baseline TREADY";
  attribute x_interface_info of baseline_tuser : signal is "xilinx.com:interface:axis:1.0 baseline TUSER";
  attribute x_interface_info of baseline_tvalid : signal is "xilinx.com:interface:axis:1.0 baseline TVALID";
  attribute x_interface_info of camera_tlast : signal is "xilinx.com:interface:axis:1.0 camera TLAST";
  attribute x_interface_info of camera_tready : signal is "xilinx.com:interface:axis:1.0 camera TREADY";
  attribute x_interface_info of camera_tuser : signal is "xilinx.com:interface:axis:1.0 camera TUSER";
  attribute x_interface_info of camera_tvalid : signal is "xilinx.com:interface:axis:1.0 camera TVALID";
  attribute x_interface_info of s_axis_tlast : signal is "xilinx.com:interface:axis:1.0 s_axis TLAST";
  attribute x_interface_info of s_axis_tready : signal is "xilinx.com:interface:axis:1.0 s_axis TREADY";
  attribute x_interface_info of s_axis_tuser : signal is "xilinx.com:interface:axis:1.0 s_axis TUSER";
  attribute x_interface_info of s_axis_tvalid : signal is "xilinx.com:interface:axis:1.0 s_axis TVALID";
  attribute x_interface_info of baseline_tdata : signal is "xilinx.com:interface:axis:1.0 baseline TDATA";
  attribute x_interface_parameter of baseline_tdata : signal is "XIL_INTERFACENAME baseline, TDATA_NUM_BYTES 3, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 0, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0";
  attribute x_interface_info of camera_tdata : signal is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute x_interface_parameter of camera_tdata : signal is "XIL_INTERFACENAME camera, TDATA_NUM_BYTES 4, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 1, HAS_TKEEP 1, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0";
  attribute x_interface_info of camera_tkeep : signal is "xilinx.com:interface:axis:1.0 camera TKEEP";
  attribute x_interface_info of camera_tstrb : signal is "xilinx.com:interface:axis:1.0 camera TSTRB";
  attribute x_interface_info of s_axis_tdata : signal is "xilinx.com:interface:axis:1.0 s_axis TDATA";
  attribute x_interface_parameter of s_axis_tdata : signal is "XIL_INTERFACENAME s_axis, TDATA_NUM_BYTES 8, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 0, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0";
begin
  baseline_tlast <= \^baseline_tlast\;
  baseline_tuser <= \^baseline_tuser\;
  camera_tkeep(3) <= \<const1>\;
  camera_tkeep(2) <= \<const1>\;
  camera_tkeep(1) <= \<const1>\;
  camera_tkeep(0) <= \<const1>\;
  camera_tlast <= \^baseline_tlast\;
  camera_tstrb(3) <= \<const1>\;
  camera_tstrb(2) <= \<const1>\;
  camera_tstrb(1) <= \<const1>\;
  camera_tstrb(0) <= \<const1>\;
  camera_tuser <= \^baseline_tuser\;
U0: entity work.kv260_video_rev3_pair_split_0_0_rev3_pair_split
     port map (
      Q(55 downto 32) => baseline_tdata(23 downto 0),
      Q(31 downto 0) => camera_tdata(31 downto 0),
      aclk => aclk,
      aresetn => aresetn,
      baseline_tlast => \^baseline_tlast\,
      baseline_tready => baseline_tready,
      baseline_tuser => \^baseline_tuser\,
      baseline_valid_reg_0 => baseline_tvalid,
      camera_tready => camera_tready,
      camera_valid_reg_0 => camera_tvalid,
      s_axis_tdata(55 downto 0) => s_axis_tdata(55 downto 0),
      s_axis_tlast => s_axis_tlast,
      s_axis_tready => s_axis_tready,
      s_axis_tuser => s_axis_tuser,
      s_axis_tvalid => s_axis_tvalid
    );
VCC: unisim.vcomponents.VCC
     port map (
      P => \<const1>\
    );
end STRUCTURE;
