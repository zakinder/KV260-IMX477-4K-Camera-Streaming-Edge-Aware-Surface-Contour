`timescale 1ns/1ps
module tb_rgb_edge_preserving_smoothing #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=12*W+8192,
    parameter string IN_HEX="", OUT_HEX="smooth_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b; logic ovr;

    localparam int XW=$clog2(W+2), YW=$clog2(H+2);
    rgb_edge_preserving_smoothing #(.MAX_W(W), .XW(XW), .YW(YW), .N_PASS(3)) dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_passes(3'd3),
        .cfg_width(XW'(W)),.cfg_height(YW'(H)),.cfg_range_shift(4'd3),.sts_overrun(ovr),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b,.m_bilateral_rgb());

    always @(posedge clk)
        if (rst_n && ovr) $fatal(1, "Spatial filter overrun");

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
