`timescale 1ns/1ps
module tb_rgb_saturation_balance #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=12*W+8192,
    parameter string IN_HEX="", OUT_HEX="saturation_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b; logic [15:0] gn; logic [7:0] ms; logic busy;

    rgb_saturation_balance dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_manual(1'b0),.cfg_gain(16'h1000),
        .cfg_target_sat(8'd45),.cfg_gmin(16'h0C00),.cfg_gmax(16'h1800),.cfg_kmax(16'h2000),.cfg_vibrance(8'd32),
        .cfg_dark_shift(4'd6),.cfg_skin_protect(1'b1),.cfg_skin_keep(5'd8),
        .sts_gain(gn),.sts_mean_sat(ms),.sts_busy(busy),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
