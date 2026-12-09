// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// --------------------------------------------------------------------------------
// Tool Version: Vivado v.2022.1 (win64) Build 3526262 Mon Apr 18 15:48:16 MDT 2022
// Date        : Mon Dec  7 13:26:00 2026
// Host        : LAPTOP-I3ECBFK4 running 64-bit major release  (build 9200)
// Command     : write_verilog -force -mode funcsim -rename_top decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix -prefix
//               decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix_ kv260_video_rev3_pair_split_0_0_sim_netlist.v
// Design      : kv260_video_rev3_pair_split_0_0
// Purpose     : This verilog netlist is a functional simulation representation of the design and should not be modified
//               or synthesized. This netlist cannot be used for SDF annotated simulation.
// Device      : xck26-sfvc784-2LV-c
// --------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

(* CHECK_LICENSE_TYPE = "kv260_video_rev3_pair_split_0_0,rev3_pair_split,{}" *) (* downgradeipidentifiedwarnings = "yes" *) (* ip_definition_source = "module_ref" *) 
(* x_core_info = "rev3_pair_split,Vivado 2022.1" *) 
(* NotValidForBitStream *)
module decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix
   (aclk,
    aresetn,
    s_axis_tdata,
    s_axis_tuser,
    s_axis_tlast,
    s_axis_tvalid,
    s_axis_tready,
    camera_tdata,
    camera_tkeep,
    camera_tstrb,
    camera_tuser,
    camera_tlast,
    camera_tvalid,
    camera_tready,
    baseline_tdata,
    baseline_tuser,
    baseline_tlast,
    baseline_tvalid,
    baseline_tready);
  (* x_interface_info = "xilinx.com:signal:clock:1.0 aclk CLK" *) (* x_interface_parameter = "XIL_INTERFACENAME aclk, ASSOCIATED_BUSIF baseline:camera:s_axis, ASSOCIATED_RESET aresetn, FREQ_HZ 299997000, FREQ_TOLERANCE_HZ 0, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, INSERT_VIP 0" *) input aclk;
  (* x_interface_info = "xilinx.com:signal:reset:1.0 aresetn RST" *) (* x_interface_parameter = "XIL_INTERFACENAME aresetn, POLARITY ACTIVE_LOW, INSERT_VIP 0" *) input aresetn;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 s_axis TDATA" *) (* x_interface_parameter = "XIL_INTERFACENAME s_axis, TDATA_NUM_BYTES 8, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 0, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0" *) input [63:0]s_axis_tdata;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 s_axis TUSER" *) input s_axis_tuser;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 s_axis TLAST" *) input s_axis_tlast;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 s_axis TVALID" *) input s_axis_tvalid;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 s_axis TREADY" *) output s_axis_tready;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) (* x_interface_parameter = "XIL_INTERFACENAME camera, TDATA_NUM_BYTES 4, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 1, HAS_TKEEP 1, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0" *) output [31:0]camera_tdata;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TKEEP" *) output [3:0]camera_tkeep;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TSTRB" *) output [3:0]camera_tstrb;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TUSER" *) output camera_tuser;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TLAST" *) output camera_tlast;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TVALID" *) output camera_tvalid;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TREADY" *) input camera_tready;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TDATA" *) (* x_interface_parameter = "XIL_INTERFACENAME baseline, TDATA_NUM_BYTES 3, TDEST_WIDTH 0, TID_WIDTH 0, TUSER_WIDTH 1, HAS_TREADY 1, HAS_TSTRB 0, HAS_TKEEP 0, HAS_TLAST 1, FREQ_HZ 299997000, PHASE 0.0, CLK_DOMAIN kv260_video_clk_wiz_1_0_clk_out1, LAYERED_METADATA undef, INSERT_VIP 0" *) output [23:0]baseline_tdata;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TUSER" *) output baseline_tuser;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TLAST" *) output baseline_tlast;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TVALID" *) output baseline_tvalid;
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TREADY" *) input baseline_tready;

  wire \<const1> ;
  wire aclk;
  wire aresetn;
  wire [23:0]baseline_tdata;
  wire baseline_tlast;
  wire baseline_tready;
  wire baseline_tuser;
  wire baseline_tvalid;
  wire [31:0]camera_tdata;
  wire camera_tready;
  wire camera_tvalid;
  wire [63:0]s_axis_tdata;
  wire s_axis_tlast;
  wire s_axis_tready;
  wire s_axis_tuser;
  wire s_axis_tvalid;

  assign camera_tkeep[3] = \<const1> ;
  assign camera_tkeep[2] = \<const1> ;
  assign camera_tkeep[1] = \<const1> ;
  assign camera_tkeep[0] = \<const1> ;
  assign camera_tlast = baseline_tlast;
  assign camera_tstrb[3] = \<const1> ;
  assign camera_tstrb[2] = \<const1> ;
  assign camera_tstrb[1] = \<const1> ;
  assign camera_tstrb[0] = \<const1> ;
  assign camera_tuser = baseline_tuser;
  decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix_rev3_pair_split U0
       (.Q({baseline_tdata,camera_tdata}),
        .aclk(aclk),
        .aresetn(aresetn),
        .baseline_tlast(baseline_tlast),
        .baseline_tready(baseline_tready),
        .baseline_tuser(baseline_tuser),
        .baseline_valid_reg_0(baseline_tvalid),
        .camera_tready(camera_tready),
        .camera_valid_reg_0(camera_tvalid),
        .s_axis_tdata(s_axis_tdata[55:0]),
        .s_axis_tlast(s_axis_tlast),
        .s_axis_tready(s_axis_tready),
        .s_axis_tuser(s_axis_tuser),
        .s_axis_tvalid(s_axis_tvalid));
  VCC VCC
       (.P(\<const1> ));
endmodule

module decalper_eb_ot_sdeen_pot_pi_dehcac_xnilix_rev3_pair_split
   (Q,
    baseline_tuser,
    baseline_tlast,
    camera_valid_reg_0,
    baseline_valid_reg_0,
    s_axis_tready,
    s_axis_tdata,
    aclk,
    s_axis_tuser,
    s_axis_tlast,
    aresetn,
    s_axis_tvalid,
    camera_tready,
    baseline_tready);
  output [55:0]Q;
  output baseline_tuser;
  output baseline_tlast;
  output camera_valid_reg_0;
  output baseline_valid_reg_0;
  output s_axis_tready;
  input [55:0]s_axis_tdata;
  input aclk;
  input s_axis_tuser;
  input s_axis_tlast;
  input aresetn;
  input s_axis_tvalid;
  input camera_tready;
  input baseline_tready;

  wire [55:0]Q;
  wire aclk;
  wire aresetn;
  wire baseline_tlast;
  wire baseline_tready;
  wire baseline_tuser;
  wire baseline_valid_i_1_n_0;
  wire baseline_valid_reg_0;
  wire camera_tready;
  wire camera_valid_i_2_n_0;
  wire camera_valid_reg_0;
  wire p_0_in;
  wire payload;
  wire [55:0]s_axis_tdata;
  wire s_axis_tlast;
  wire s_axis_tready;
  wire s_axis_tuser;
  wire s_axis_tvalid;

  (* SOFT_HLUTNM = "soft_lutpair0" *) 
  LUT5 #(
    .INIT(32'hA0AAECEE)) 
    baseline_valid_i_1
       (.I0(s_axis_tvalid),
        .I1(baseline_valid_reg_0),
        .I2(camera_tready),
        .I3(camera_valid_reg_0),
        .I4(baseline_tready),
        .O(baseline_valid_i_1_n_0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TVALID" *) 
  FDRE baseline_valid_reg
       (.C(aclk),
        .CE(1'b1),
        .D(baseline_valid_i_1_n_0),
        .Q(baseline_valid_reg_0),
        .R(p_0_in));
  LUT1 #(
    .INIT(2'h1)) 
    camera_valid_i_1
       (.I0(aresetn),
        .O(p_0_in));
  (* SOFT_HLUTNM = "soft_lutpair0" *) 
  LUT5 #(
    .INIT(32'h8A8AFF8A)) 
    camera_valid_i_2
       (.I0(s_axis_tvalid),
        .I1(baseline_tready),
        .I2(baseline_valid_reg_0),
        .I3(camera_valid_reg_0),
        .I4(camera_tready),
        .O(camera_valid_i_2_n_0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TVALID" *) 
  FDRE camera_valid_reg
       (.C(aclk),
        .CE(1'b1),
        .D(camera_valid_i_2_n_0),
        .Q(camera_valid_reg_0),
        .R(p_0_in));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TLAST" *) 
  FDRE eol_reg
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tlast),
        .Q(baseline_tlast),
        .R(1'b0));
  LUT6 #(
    .INIT(64'h8808880800008808)) 
    \payload[31]_i_1 
       (.I0(aresetn),
        .I1(s_axis_tvalid),
        .I2(camera_valid_reg_0),
        .I3(camera_tready),
        .I4(baseline_valid_reg_0),
        .I5(baseline_tready),
        .O(payload));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[0] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[0]),
        .Q(Q[0]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[10] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[10]),
        .Q(Q[10]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[11] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[11]),
        .Q(Q[11]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[12] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[12]),
        .Q(Q[12]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[13] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[13]),
        .Q(Q[13]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[14] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[14]),
        .Q(Q[14]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[15] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[15]),
        .Q(Q[15]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[16] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[16]),
        .Q(Q[16]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[17] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[17]),
        .Q(Q[17]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[18] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[18]),
        .Q(Q[18]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[19] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[19]),
        .Q(Q[19]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[1] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[1]),
        .Q(Q[1]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[20] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[20]),
        .Q(Q[20]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[21] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[21]),
        .Q(Q[21]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[22] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[22]),
        .Q(Q[22]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[23] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[23]),
        .Q(Q[23]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[24] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[24]),
        .Q(Q[24]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[25] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[25]),
        .Q(Q[25]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[26] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[26]),
        .Q(Q[26]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[27] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[27]),
        .Q(Q[27]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[28] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[28]),
        .Q(Q[28]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[29] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[29]),
        .Q(Q[29]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[2] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[2]),
        .Q(Q[2]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[30] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[30]),
        .Q(Q[30]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[31] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[31]),
        .Q(Q[31]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[32] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[32]),
        .Q(Q[32]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[33] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[33]),
        .Q(Q[33]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[34] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[34]),
        .Q(Q[34]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[35] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[35]),
        .Q(Q[35]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[36] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[36]),
        .Q(Q[36]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[37] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[37]),
        .Q(Q[37]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[38] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[38]),
        .Q(Q[38]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[39] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[39]),
        .Q(Q[39]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[3] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[3]),
        .Q(Q[3]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[40] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[40]),
        .Q(Q[40]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[41] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[41]),
        .Q(Q[41]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[42] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[42]),
        .Q(Q[42]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[43] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[43]),
        .Q(Q[43]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[44] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[44]),
        .Q(Q[44]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[45] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[45]),
        .Q(Q[45]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[46] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[46]),
        .Q(Q[46]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[47] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[47]),
        .Q(Q[47]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[48] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[48]),
        .Q(Q[48]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[49] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[49]),
        .Q(Q[49]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[4] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[4]),
        .Q(Q[4]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[50] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[50]),
        .Q(Q[50]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[51] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[51]),
        .Q(Q[51]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[52] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[52]),
        .Q(Q[52]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[53] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[53]),
        .Q(Q[53]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[54] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[54]),
        .Q(Q[54]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[55] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[55]),
        .Q(Q[55]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[5] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[5]),
        .Q(Q[5]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[6] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[6]),
        .Q(Q[6]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[7] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[7]),
        .Q(Q[7]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[8] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[8]),
        .Q(Q[8]),
        .R(1'b0));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 camera TDATA" *) 
  FDRE \payload_reg[9] 
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tdata[9]),
        .Q(Q[9]),
        .R(1'b0));
  LUT5 #(
    .INIT(32'h8A008A8A)) 
    s_axis_tready_INST_0
       (.I0(aresetn),
        .I1(baseline_tready),
        .I2(baseline_valid_reg_0),
        .I3(camera_tready),
        .I4(camera_valid_reg_0),
        .O(s_axis_tready));
  (* x_interface_info = "xilinx.com:interface:axis:1.0 baseline TUSER" *) 
  FDRE sof_reg
       (.C(aclk),
        .CE(payload),
        .D(s_axis_tuser),
        .Q(baseline_tuser),
        .R(1'b0));
endmodule
`ifndef GLBL
`define GLBL
`timescale  1 ps / 1 ps

module glbl ();

    parameter ROC_WIDTH = 100000;
    parameter TOC_WIDTH = 0;
    parameter GRES_WIDTH = 10000;
    parameter GRES_START = 10000;

//--------   STARTUP Globals --------------
    wire GSR;
    wire GTS;
    wire GWE;
    wire PRLD;
    wire GRESTORE;
    tri1 p_up_tmp;
    tri (weak1, strong0) PLL_LOCKG = p_up_tmp;

    wire PROGB_GLBL;
    wire CCLKO_GLBL;
    wire FCSBO_GLBL;
    wire [3:0] DO_GLBL;
    wire [3:0] DI_GLBL;
   
    reg GSR_int;
    reg GTS_int;
    reg PRLD_int;
    reg GRESTORE_int;

//--------   JTAG Globals --------------
    wire JTAG_TDO_GLBL;
    wire JTAG_TCK_GLBL;
    wire JTAG_TDI_GLBL;
    wire JTAG_TMS_GLBL;
    wire JTAG_TRST_GLBL;

    reg JTAG_CAPTURE_GLBL;
    reg JTAG_RESET_GLBL;
    reg JTAG_SHIFT_GLBL;
    reg JTAG_UPDATE_GLBL;
    reg JTAG_RUNTEST_GLBL;

    reg JTAG_SEL1_GLBL = 0;
    reg JTAG_SEL2_GLBL = 0 ;
    reg JTAG_SEL3_GLBL = 0;
    reg JTAG_SEL4_GLBL = 0;

    reg JTAG_USER_TDO1_GLBL = 1'bz;
    reg JTAG_USER_TDO2_GLBL = 1'bz;
    reg JTAG_USER_TDO3_GLBL = 1'bz;
    reg JTAG_USER_TDO4_GLBL = 1'bz;

    assign (strong1, weak0) GSR = GSR_int;
    assign (strong1, weak0) GTS = GTS_int;
    assign (weak1, weak0) PRLD = PRLD_int;
    assign (strong1, weak0) GRESTORE = GRESTORE_int;

    initial begin
	GSR_int = 1'b1;
	PRLD_int = 1'b1;
	#(ROC_WIDTH)
	GSR_int = 1'b0;
	PRLD_int = 1'b0;
    end

    initial begin
	GTS_int = 1'b1;
	#(TOC_WIDTH)
	GTS_int = 1'b0;
    end

    initial begin 
	GRESTORE_int = 1'b0;
	#(GRES_START);
	GRESTORE_int = 1'b1;
	#(GRES_WIDTH);
	GRESTORE_int = 1'b0;
    end

endmodule
`endif
