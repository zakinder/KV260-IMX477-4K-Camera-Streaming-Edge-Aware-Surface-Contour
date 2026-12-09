`timescale 1ns/1ps
module tb_rgb_exposure_balance_automatic_exposure_digital_gain #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=512,
    parameter string IN_HEX="", OUT_HEX="ae_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b;
    logic [15:0] gn; logic [7:0] my, hy; logic busy;

    rgb_exposure_balance_automatic_exposure_digital_gain dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_manual(1'b0),.cfg_gain(16'h1000),
        .cfg_target(8'd110),.cfg_hl_target(8'd235),.cfg_hl_protect(1'b1),.cfg_softclip(1'b0),.cfg_center_wt(3'd2),
        .cfg_gmin(16'h0800),.cfg_gmax(16'h4000),.cfg_width(13'(W)),.cfg_height(13'(H)),
        .sts_gain(gn),.sts_mean_y(my),.sts_hl_y(hy),.sts_busy(busy),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
