`timescale 1ns/1ps
module tb_rgb_colour_balance #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=512,
    parameter string IN_HEX="", OUT_HEX="balanced_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b;
    logic [15:0] gr,gg,gb; logic ug;

    rgb_colour_balance dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_manual(1'b0),
        .cfg_gain_r(16'h1000),.cfg_gain_g(16'h1000),.cfg_gain_b(16'h1000),
        .sts_gain_r(gr),.sts_gain_g(gg),.sts_gain_b(gb),.sts_used_gray(ug),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
