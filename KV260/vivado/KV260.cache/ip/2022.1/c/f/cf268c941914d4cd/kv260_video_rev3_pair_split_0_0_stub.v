// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// --------------------------------------------------------------------------------
// Tool Version: Vivado v.2022.1 (win64) Build 3526262 Mon Apr 18 15:48:16 MDT 2022
// Date        : Mon Dec  7 13:26:00 2026
// Host        : LAPTOP-I3ECBFK4 running 64-bit major release  (build 9200)
// Command     : write_verilog -force -mode synth_stub -rename_top decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix -prefix
//               decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix_ kv260_video_rev3_pair_split_0_0_stub.v
// Design      : kv260_video_rev3_pair_split_0_0
// Purpose     : Stub declaration of top-level module interface
// Device      : xck26-sfvc784-2LV-c
// --------------------------------------------------------------------------------

// This empty module with port declaration file causes synthesis tools to infer a black box for IP.
// The synthesis directives are for Synopsys Synplify support to prevent IO buffer insertion.
// Please paste the declaration into a Verilog source file or add the file as an additional source.
(* x_core_info = "rev3_pair_split,Vivado 2022.1" *)
module decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix(aclk, aresetn, s_axis_tdata, s_axis_tuser, 
  s_axis_tlast, s_axis_tvalid, s_axis_tready, camera_tdata, camera_tkeep, camera_tstrb, 
  camera_tuser, camera_tlast, camera_tvalid, camera_tready, baseline_tdata, baseline_tuser, 
  baseline_tlast, baseline_tvalid, baseline_tready)
/* synthesis syn_black_box black_box_pad_pin="aclk,aresetn,s_axis_tdata[63:0],s_axis_tuser,s_axis_tlast,s_axis_tvalid,s_axis_tready,camera_tdata[31:0],camera_tkeep[3:0],camera_tstrb[3:0],camera_tuser,camera_tlast,camera_tvalid,camera_tready,baseline_tdata[23:0],baseline_tuser,baseline_tlast,baseline_tvalid,baseline_tready" */;
  input aclk;
  input aresetn;
  input [63:0]s_axis_tdata;
  input s_axis_tuser;
  input s_axis_tlast;
  input s_axis_tvalid;
  output s_axis_tready;
  output [31:0]camera_tdata;
  output [3:0]camera_tkeep;
  output [3:0]camera_tstrb;
  output camera_tuser;
  output camera_tlast;
  output camera_tvalid;
  input camera_tready;
  output [23:0]baseline_tdata;
  output baseline_tuser;
  output baseline_tlast;
  output baseline_tvalid;
  input baseline_tready;
endmodule
