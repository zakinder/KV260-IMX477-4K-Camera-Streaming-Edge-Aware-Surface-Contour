`timescale 1ns/1ps
module tb_rgb_colour_correction_colour_matrix #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=512,
    parameter string IN_HEX="", OUT_HEX="ccm_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b;
    logic signed [15:0] cc [9]; logic signed [9:0] oo [3]; logic [31:0] nclip;
    initial begin cc='{16'sd1024,0,0,0,16'sd1024,0,0,0,16'sd1024}; oo='{0,0,0}; end

    rgb_colour_correction_colour_matrix dut(.clk,.rst_n,.cfg_sel(2'd0),.cfg_c(cc),.cfg_o(oo),
        .sts_clip_count(nclip),.s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
