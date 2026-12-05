`timescale 1ns/1ps
module tb_rgb_contrast_balance_histogram #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=12*W+8192,
    parameter string IN_HEX="", OUT_HEX="contrast_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b; logic [7:0] lo, hi; logic [15:0] gn; logic busy;

    rgb_contrast_balance_histogram dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_manual(1'b0),.cfg_lo(8'd0),.cfg_hi(8'd255),
        .cfg_out_lo(8'd0),.cfg_out_hi(8'd255),.cfg_min_span(8'd64),.cfg_gmax(16'h3000),.cfg_strength(5'd16),
        .sts_lo(lo),.sts_hi(hi),.sts_gain(gn),.sts_busy(busy),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
