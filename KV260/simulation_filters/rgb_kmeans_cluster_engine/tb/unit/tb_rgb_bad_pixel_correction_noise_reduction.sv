`timescale 1ns/1ps
module tb_rgb_bad_pixel_correction_noise_reduction #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=512,
    parameter string IN_HEX="", OUT_HEX="nr_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b; logic ovr; logic [31:0] nbad;

    rgb_bad_pixel_correction_noise_reduction #(.MAX_W(W), .XW($clog2(W+2)), .YW($clog2(H+2))) dut(.clk,.rst_n,.cfg_enable(1'b1),.cfg_dpc_en(1'b1),.cfg_nr_en(1'b1),
        .cfg_width($clog2(W+2)'(W)),.cfg_height($clog2(H+2)'(H)),.cfg_dpc_th(8'd40),.cfg_nr_th(8'd12),.cfg_nr_strength(5'd8),
        .sts_overrun(ovr),.sts_bad_pixels(nbad),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b);

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
