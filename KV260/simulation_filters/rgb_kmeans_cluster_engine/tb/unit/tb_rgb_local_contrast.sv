`timescale 1ns/1ps
module tb_rgb_local_contrast #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=12*W+8192,
    parameter string IN_HEX="", OUT_HEX="local_contrast_rgb.hex"
)();
    logic clk, rst_n;
    logic s_valid, s_sof, s_eol; logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol; logic [7:0] m_r,m_g,m_b; logic busy;
    localparam int TWD=(W+15)/16, THD=(H+7)/8;

    rgb_local_contrast dut(.clk,.rst_n,.cfg_enable(1'b1),
        .cfg_tile_w(13'(TWD)),.cfg_tile_h(13'(THD)),.cfg_height(13'(H)),.cfg_inv_tw(17'(65536/TWD)),.cfg_inv_th(17'(65536/THD)),
        .cfg_detail(6'd6),.cfg_equal(6'd4),.cfg_mid(8'd128),.cfg_limit(8'd32),.sts_busy(busy),
        .s_valid,.s_sof,.s_eol,.s_r,.s_g,.s_b,.m_valid,.m_sof,.m_eol,.m_r,.m_g,.m_b,
        .tile_y_s4(),.tile_rb_s4(),.tile_ready_s4());

    rgb_stage_image_driver #(
        .W(W), .H(H), .NF(NF), .HBLANK(HBLANK), .VBLANK(VBLANK),
        .IN_HEX(IN_HEX), .OUT_HEX(OUT_HEX)
    ) image_driver(.*);
endmodule
