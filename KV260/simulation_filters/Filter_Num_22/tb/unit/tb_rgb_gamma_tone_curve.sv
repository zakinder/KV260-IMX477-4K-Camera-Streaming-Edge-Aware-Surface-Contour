`timescale 1ns/1ps
module tb_rgb_gamma_tone_curve #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=12*W+8192,
    parameter string IN_HEX="", OUT_HEX="gamma_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b; logic bk, pend;

    rgb_gamma_tone_curve #(.INIT_FILE("gamma_cartoon.hex")) dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_link(1'b1),.cfg_swap(1'b0),
        .lut_we(1'b0),.lut_ch(2'd3),.lut_addr(8'd0),.lut_data(8'd0),.sts_bank(bk),.sts_swap_pending(pend),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
