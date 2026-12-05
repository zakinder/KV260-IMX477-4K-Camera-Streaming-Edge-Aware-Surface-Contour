// RGB888 conditioning for the K-means centroid comparisons. Geometry is the
// active raster size. Invalid clocks may appear between any two input pixels.
module rgb_precluster_pipeline #(
    parameter integer FRAME_WIDTH  = 2048,
    parameter integer FRAME_HEIGHT = 1152
)(
    input  logic       clk, rst_n,
    input  logic       s_valid, s_sof, s_eol,
    input  logic [7:0] s_r, s_g, s_b,
    output logic       m_valid, m_sof, m_eol, m_eof,
    output logic [7:0] m_r, m_g, m_b
);
    // Counters have room for the extent itself, including power-of-two widths.
    localparam int XW = $clog2(FRAME_WIDTH + 2);
    localparam int YW = $clog2(FRAME_HEIGHT + 2);
    localparam logic [XW-1:0] WIDTH  = XW'(FRAME_WIDTH);
    localparam logic [YW-1:0] HEIGHT = YW'(FRAME_HEIGHT);

    typedef struct packed {
        logic valid, sof, eol;
        logic [7:0] r, g, b;
    } pixel_t;
    pixel_t black, clean, balanced, corrected;

    rgb_black_level_pedestal_removal black_level (
        .clk, .rst_n, .cfg_enable(1'b1), .cfg_manual(1'b0), .cfg_link(1'b1),
        .cfg_bl_r('0), .cfg_bl_g('0), .cfg_bl_b('0),
        .sts_bl_r(), .sts_bl_g(), .sts_bl_b(), .sts_busy(),
        .s_valid, .s_sof, .s_eol, .s_r, .s_g, .s_b,
        .m_valid(black.valid), .m_sof(black.sof), .m_eol(black.eol),
        .m_r(black.r), .m_g(black.g), .m_b(black.b)
    );

    rgb_bad_pixel_correction_noise_reduction #(
        .MAX_W(FRAME_WIDTH), .XW(XW), .YW(YW)
    ) noise_reduction (
        .clk, .rst_n, .cfg_enable(1'b1), .cfg_dpc_en(1'b1), .cfg_nr_en(1'b1),
        .cfg_width(WIDTH), .cfg_height(HEIGHT), .cfg_dpc_th(8'd40),
        .cfg_nr_th(8'd12), .cfg_nr_strength(5'd8),
        .sts_overrun(), .sts_bad_pixels(),
        .s_valid(black.valid), .s_sof(black.sof), .s_eol(black.eol),
        .s_r(black.r), .s_g(black.g), .s_b(black.b),
        .m_valid(clean.valid), .m_sof(clean.sof), .m_eol(clean.eol),
        .m_r(clean.r), .m_g(clean.g), .m_b(clean.b)
    );

    rgb_colour_balance white_balance (
        .clk, .rst_n, .cfg_enable(1'b1), .cfg_manual(1'b0),
        .cfg_gain_r(16'h1000), .cfg_gain_g(16'h1000), .cfg_gain_b(16'h1000),
        .sts_gain_r(), .sts_gain_g(), .sts_gain_b(), .sts_used_gray(),
        .s_valid(clean.valid), .s_sof(clean.sof), .s_eol(clean.eol),
        .s_r(clean.r), .s_g(clean.g), .s_b(clean.b),
        .m_valid(balanced.valid), .m_sof(balanced.sof), .m_eol(balanced.eol),
        .m_r(balanced.r), .m_g(balanced.g), .m_b(balanced.b)
    );

    // Keep neutral tones neutral until a measured camera matrix is available.
    rgb_colour_correction_colour_matrix colour_matrix (
        .clk, .rst_n, .cfg_sel(2'd0), .cfg_c('{default:'0}), .cfg_o('{default:'0}),
        .sts_clip_count(),
        .s_valid(balanced.valid), .s_sof(balanced.sof), .s_eol(balanced.eol),
        .s_r(balanced.r), .s_g(balanced.g), .s_b(balanced.b),
        .m_valid(corrected.valid), .m_sof(corrected.sof), .m_eol(corrected.eol),
        .m_r(corrected.r), .m_g(corrected.g), .m_b(corrected.b)
    );

    rgb_exposure_balance_automatic_exposure_digital_gain #(
        .XW(XW), .YW(YW)
    ) exposure (
        .clk, .rst_n, .cfg_enable(1'b1), .cfg_manual(1'b0), .cfg_gain(16'h1000),
        .cfg_target(8'd110), .cfg_hl_target(8'd235), .cfg_hl_protect(1'b1),
        .cfg_softclip(1'b0), .cfg_center_wt(3'd2),
        .cfg_gmin(16'h0800), .cfg_gmax(16'h4000), .cfg_width(WIDTH), .cfg_height(HEIGHT),
        .sts_gain(), .sts_mean_y(), .sts_hl_y(), .sts_busy(),
        .s_valid(corrected.valid), .s_sof(corrected.sof), .s_eol(corrected.eol),
        .s_r(corrected.r), .s_g(corrected.g), .s_b(corrected.b),
        .m_valid, .m_sof, .m_eol, .m_r, .m_g, .m_b
    );

    // Count the lines actually emitted by the spatial filter. A cycle delay
    // from input EOF would be wrong when the filter drains over a valid gap.
    logic [YW-1:0] row;
    wire [YW-1:0] current_row = m_sof ? '0 : row;
    assign m_eof = m_valid && m_eol && current_row == HEIGHT - 1'b1;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) row <= '0;
        else if (m_valid) begin
            if (m_eof)       row <= '0;
            else if (m_eol)  row <= current_row + 1'b1;
            else if (m_sof)  row <= '0;
        end
    end
endmodule
