-- (c) Copyright 1995-2026 Xilinx, Inc. All rights reserved.
-- 
-- This file contains confidential and proprietary information
-- of Xilinx, Inc. and is protected under U.S. and
-- international copyright and other intellectual property
-- laws.
-- 
-- DISCLAIMER
-- This disclaimer is not a license and does not grant any
-- rights to the materials distributed herewith. Except as
-- otherwise provided in a valid license issued to you by
-- Xilinx, and to the maximum extent permitted by applicable
-- law: (1) THESE MATERIALS ARE MADE AVAILABLE "AS IS" AND
-- WITH ALL FAULTS, AND XILINX HEREBY DISCLAIMS ALL WARRANTIES
-- AND CONDITIONS, EXPRESS, IMPLIED, OR STATUTORY, INCLUDING
-- BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY, NON-
-- INFRINGEMENT, OR FITNESS FOR ANY PARTICULAR PURPOSE; and
-- (2) Xilinx shall not be liable (whether in contract or tort,
-- including negligence, or under any other theory of
-- liability) for any loss or damage of any kind or nature
-- related to, arising under or in connection with these
-- materials, including for any direct, or any indirect,
-- special, incidental, or consequential loss or damage
-- (including loss of data, profits, goodwill, or any type of
-- loss or damage suffered as a result of any action brought
-- by a third party) even if such damage or loss was
-- reasonably foreseeable or Xilinx had been advised of the
-- possibility of the same.
-- 
-- CRITICAL APPLICATIONS
-- Xilinx products are not designed or intended to be fail-
-- safe, or for use in any application requiring fail-safe
-- performance, such as life-support or safety devices or
-- systems, Class III medical devices, nuclear facilities,
-- applications related to the deployment of airbags, or any
-- other applications that could lead to death, personal
-- injury, or severe property or environmental damage
-- (individually and collectively, "Critical
-- Applications"). Customer assumes the sole risk and
-- liability of any use of Xilinx products in Critical
-- Applications, subject only to applicable laws and
-- regulations governing limitations on product liability.
-- 
-- THIS COPYRIGHT NOTICE AND DISCLAIMER MUST BE RETAINED AS
-- PART OF THIS FILE AT ALL TIMES.
-- 
-- DO NOT MODIFY THIS FILE.

-- IP VLNV: xilinx.com:module_ref:rev3_pair_split:1.0
-- IP Revision: 1

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY kv260_video_rev3_pair_split_0_0 IS
  PORT (
    aclk : IN STD_LOGIC;
    aresetn : IN STD_LOGIC;
    s_axis_tdata : IN STD_LOGIC_VECTOR(63 DOWNTO 0);
    s_axis_tuser : IN STD_LOGIC;
    s_axis_tlast : IN STD_LOGIC;
    s_axis_tvalid : IN STD_LOGIC;
    s_axis_tready : OUT STD_LOGIC;
    camera_tdata : OUT STD_LOGIC_VECTOR(31 DOWNTO 0);
    camera_tkeep : OUT STD_LOGIC_VECTOR(3 DOWNTO 0);
    camera_tstrb : OUT STD_LOGIC_VECTOR(3 DOWNTO 0);
    camera_tuser : OUT STD_LOGIC;
    camera_tlast : OUT STD_LOGIC;
    camera_tvalid : OUT STD_LOGIC;
    camera_tready : IN STD_LOGIC;
    baseline_tdata : OUT STD_LOGIC_VECTOR(23 DOWNTO 0);
    baseline_tuser : OUT STD_LOGIC;
    baseline_tlast : OUT STD_LOGIC;
    baseline_tvalid : OUT STD_LOGIC;
    baseline_tready : IN STD_LOGIC
  );
END kv260_video_rev3_pair_split_0_0;

ARCHITECTURE kv260_video_rev3_pair_split_0_0_arch OF kv260_video_rev3_pair_split_0_0 IS
  ATTRIBUTE DowngradeIPIdentifiedWarnings : STRING;
  ATTRIBUTE DowngradeIPIdentifiedWarnings OF kv260_video_rev3_pair_split_0_0_arch: ARCHITECTURE IS "yes";
  COMPONENT rev3_pair_split IS
    PORT (
      aclk : IN STD_LOGIC;
      aresetn : IN STD_LOGIC;
      s_axis_tdata : IN STD_LOGIC_VECTOR(63 DOWNTO 0);
      s_axis_tuser : IN STD_LOGIC;
      s_axis_tlast : IN STD_LOGIC;
      s_axis_tvalid : IN STD_LOGIC;
      s_axis_tready : OUT STD_LOGIC;
      camera_tdata : OUT STD_LOGIC_VECTOR(31 DOWNTO 0);
      camera_tkeep : OUT STD_LOGIC_VECTOR(3 DOWNTO 0);
      camera_tstrb : OUT STD_LOGIC_VECTOR(3 DOWNTO 0);
      camera_tuser : OUT STD_LOGIC;
      camera_tlast : OUT STD_LOGIC;
      camera_tvalid : OUT STD_LOGIC;
      camera_tready : IN STD_LOGIC;
      baseline_tdata : OUT STD_LOGIC_VECTOR(23 DOWNTO 0);
      baseline_tuser : OUT STD_LOGIC;
      baseline_tlast : OUT STD_LOGIC;
      baseline_tvalid : OUT STD_LOGIC;
      baseline_tready : IN STD_LOGIC
    );
  END COMPONENT rev3_pair_split;
  ATTRIBUTE X_CORE_INFO : STRING;
  ATTRIBUTE X_CORE_INFO OF kv260_video_rev3_pair_split_0_0_arch: ARCHITECTURE IS "rev3_pair_split,Vivado 2022.1";
  ATTRIBUTE CHECK_LICENSE_TYPE : STRING;
  ATTRIBUTE CHECK_LICENSE_TYPE OF kv260_video_rev3_pair_split_0_0_arch : ARCHITECTURE IS "kv260_video_rev3_pair_split_0_0,rev3_pair_split,{}";
  ATTRIBUTE CORE_GENERATION_INFO : STRING;
  ATTRIBUTE CORE_GENERATION_INFO OF kv260_video_rev3_pair_split_0_0_arch: ARCHITECTURE IS "kv260_video_rev3_pair_split_0_0,rev3_pair_split,{x_ipProduct=Vivado 2022.1,x_ipVendor=xilinx.com,x_ipLibrary=module_ref,x_ipName=rev3_pair_split,x_ipVersion=1.0,x_ipCoreRevision=1,x_ipLanguage=VHDL,x_ipSimLanguage=MIXED}";
  ATTRIBUTE IP_DEFINITION_SOURCE : STRING;
  ATTRIBUTE IP_DEFINITION_SOURCE OF kv260_video_rev3_pair_split_0_0_arch: ARCHITECTURE IS "module_ref";
  ATTRIBUTE X_INTERFACE_INFO : STRING;
  ATTRIBUTE X_INTERFACE_PARAMETER : STRING;
  ATTRIBUTE X_INTERFACE_PARAMETER OF aclk: SIGNAL IS "XIL_INTERFACENAME aclk, ASSOCIATED_BUSIF baseline:camera:s_axis, ASSOCIATED_RESET aresetn, FREQ_HZ 299997000, FREQ_TOLERANCE_HZ 0, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, INSERT_VIP 0";
  ATTRIBUTE X_INTERFACE_INFO OF aclk: SIGNAL IS "xilinx.com:signal:clock:1.0 aclk CLK";
  ATTRIBUTE X_INTERFACE_PARAMETER OF aresetn: SIGNAL IS "XIL_INTERFACENAME aresetn, POLARITY ACTIVE_LOW, INSERT_VIP 0";
  ATTRIBUTE X_INTERFACE_INFO OF aresetn: SIGNAL IS "xilinx.com:signal:reset:1.0 aresetn RST";
  ATTRIBUTE X_INTERFACE_PARAMETER OF baseline_tdata: SIGNAL IS "XIL_INTERFACENAME baseline, TDATA_NUM_BYTES 3, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 0, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0";
  ATTRIBUTE X_INTERFACE_INFO OF baseline_tdata: SIGNAL IS "xilinx.com:interface:axis:1.0 baseline TDATA";
  ATTRIBUTE X_INTERFACE_INFO OF baseline_tlast: SIGNAL IS "xilinx.com:interface:axis:1.0 baseline TLAST";
  ATTRIBUTE X_INTERFACE_INFO OF baseline_tready: SIGNAL IS "xilinx.com:interface:axis:1.0 baseline TREADY";
  ATTRIBUTE X_INTERFACE_INFO OF baseline_tuser: SIGNAL IS "xilinx.com:interface:axis:1.0 baseline TUSER";
  ATTRIBUTE X_INTERFACE_INFO OF baseline_tvalid: SIGNAL IS "xilinx.com:interface:axis:1.0 baseline TVALID";
  ATTRIBUTE X_INTERFACE_PARAMETER OF camera_tdata: SIGNAL IS "XIL_INTERFACENAME camera, TDATA_NUM_BYTES 4, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 1, HAS_TKEEP 1, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0";
  ATTRIBUTE X_INTERFACE_INFO OF camera_tdata: SIGNAL IS "xilinx.com:interface:axis:1.0 camera TDATA";
  ATTRIBUTE X_INTERFACE_INFO OF camera_tkeep: SIGNAL IS "xilinx.com:interface:axis:1.0 camera TKEEP";
  ATTRIBUTE X_INTERFACE_INFO OF camera_tlast: SIGNAL IS "xilinx.com:interface:axis:1.0 camera TLAST";
  ATTRIBUTE X_INTERFACE_INFO OF camera_tready: SIGNAL IS "xilinx.com:interface:axis:1.0 camera TREADY";
  ATTRIBUTE X_INTERFACE_INFO OF camera_tstrb: SIGNAL IS "xilinx.com:interface:axis:1.0 camera TSTRB";
  ATTRIBUTE X_INTERFACE_INFO OF camera_tuser: SIGNAL IS "xilinx.com:interface:axis:1.0 camera TUSER";
  ATTRIBUTE X_INTERFACE_INFO OF camera_tvalid: SIGNAL IS "xilinx.com:interface:axis:1.0 camera TVALID";
  ATTRIBUTE X_INTERFACE_PARAMETER OF s_axis_tdata: SIGNAL IS "XIL_INTERFACENAME s_axis, TDATA_NUM_BYTES 8, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 0, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0";
  ATTRIBUTE X_INTERFACE_INFO OF s_axis_tdata: SIGNAL IS "xilinx.com:interface:axis:1.0 s_axis TDATA";
  ATTRIBUTE X_INTERFACE_INFO OF s_axis_tlast: SIGNAL IS "xilinx.com:interface:axis:1.0 s_axis TLAST";
  ATTRIBUTE X_INTERFACE_INFO OF s_axis_tready: SIGNAL IS "xilinx.com:interface:axis:1.0 s_axis TREADY";
  ATTRIBUTE X_INTERFACE_INFO OF s_axis_tuser: SIGNAL IS "xilinx.com:interface:axis:1.0 s_axis TUSER";
  ATTRIBUTE X_INTERFACE_INFO OF s_axis_tvalid: SIGNAL IS "xilinx.com:interface:axis:1.0 s_axis TVALID";
BEGIN
  U0 : rev3_pair_split
    PORT MAP (
      aclk => aclk,
      aresetn => aresetn,
      s_axis_tdata => s_axis_tdata,
      s_axis_tuser => s_axis_tuser,
      s_axis_tlast => s_axis_tlast,
      s_axis_tvalid => s_axis_tvalid,
      s_axis_tready => s_axis_tready,
      camera_tdata => camera_tdata,
      camera_tkeep => camera_tkeep,
      camera_tstrb => camera_tstrb,
      camera_tuser => camera_tuser,
      camera_tlast => camera_tlast,
      camera_tvalid => camera_tvalid,
      camera_tready => camera_tready,
      baseline_tdata => baseline_tdata,
      baseline_tuser => baseline_tuser,
      baseline_tlast => baseline_tlast,
      baseline_tvalid => baseline_tvalid,
      baseline_tready => baseline_tready
    );
END kv260_video_rev3_pair_split_0_0_arch;
