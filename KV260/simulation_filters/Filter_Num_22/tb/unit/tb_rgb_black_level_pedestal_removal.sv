`timescale 1ns/1ps
module tb_rgb_black_level_pedestal_removal #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=512,
    parameter string IN_HEX="", OUT_HEX="blacklevel_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b;
    logic [7:0] br,bg,bb; logic busy;

    rgb_black_level_pedestal_removal dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_manual(1'b0),.cfg_link(1'b1),
        .cfg_bl_r(8'd0),.cfg_bl_g(8'd0),.cfg_bl_b(8'd0),.sts_bl_r(br),.sts_bl_g(bg),.sts_bl_b(bb),.sts_busy(busy),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
