// RGB888 conditioning for the K-means centroid comparisons. Geometry is the
// active raster size. Invalid clocks may appear between any two input pixels.
module rgb_image_balance #(
    parameter integer FRAME_WIDTH  = 2048,
    parameter integer FRAME_HEIGHT = 1152,
    parameter bit GREEN_SURFACES = 1,
    parameter bit REFERENCE_BALANCE = 1,
    parameter integer PRESERVE_CAMERA_GAIN = 0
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

    // Rounded-up tiles cover every valid pixel, including partial edge tiles.
    localparam int TILES_X = 16, TILES_Y = 8;
    localparam int TILE_WIDTH  = (FRAME_WIDTH  + TILES_X - 1) / TILES_X;
    localparam int TILE_HEIGHT = (FRAME_HEIGHT + TILES_Y - 1) / TILES_Y;

    typedef struct packed {
        logic valid, sof, eol;
        logic [7:0] r, g, b;
    } pixel_t;
    pixel_t black, clean, balanced, corrected, exposed;
    pixel_t contrast, toned, local_contrast, saturated;

    // Capture metadata selects this profile. The RTL never uses a photo ID.
    localparam bit CAMERA = PRESERVE_CAMERA_GAIN != 0;
    logic [7:0] linked_pedestal;
    rgb_black_level_pedestal_removal black_level (
        .clk, .rst_n, .cfg_enable(!CAMERA), .cfg_manual(1'b0), .cfg_link(1'b1),
        .cfg_bl_r('0), .cfg_bl_g('0), .cfg_bl_b('0),
        .sts_bl_r(linked_pedestal), .sts_bl_g(), .sts_bl_b(), .sts_busy(),
        .s_valid, .s_sof, .s_eol, .s_r, .s_g, .s_b,
        .m_valid(black.valid), .m_sof(black.sof), .m_eol(black.eol),
        .m_r(black.r), .m_g(black.g), .m_b(black.b)
    );

    rgb_bad_pixel_correction_noise_reduction #(
        .MAX_W(FRAME_WIDTH), .XW(XW), .YW(YW), .JOINT_RGB(1)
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
        .clk, .rst_n, .cfg_enable(!CAMERA), .cfg_manual(1'b0),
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
        .clk, .rst_n, .cfg_enable(!CAMERA), .cfg_manual(1'b0), .cfg_gain(16'h1000),
        .cfg_target(8'd110), .cfg_hl_target(8'd235), .cfg_hl_protect(1'b1),
        .cfg_softclip(1'b0), .cfg_center_wt(3'd2),
        .cfg_gmin(16'h0800), .cfg_gmax(16'h4000), .cfg_width(WIDTH), .cfg_height(HEIGHT),
        .sts_gain(), .sts_mean_y(), .sts_hl_y(), .sts_busy(),
        .s_valid(corrected.valid), .s_sof(corrected.sof), .s_eol(corrected.eol),
        .s_r(corrected.r), .s_g(corrected.g), .s_b(corrected.b),
        .m_valid(exposed.valid), .m_sof(exposed.sof), .m_eol(exposed.eol),
        .m_r(exposed.r), .m_g(exposed.g), .m_b(exposed.b)
    );

    rgb_contrast_balance_histogram histogram_stretch (
        .clk, .rst_n, .cfg_enable(!CAMERA), .cfg_manual(1'b0),
        .cfg_lo(8'd0), .cfg_hi(8'd255), .cfg_out_lo(8'd0), .cfg_out_hi(8'd255),
        .cfg_min_span(8'd64), .cfg_gmax(16'h3000), .cfg_strength(5'd8),
        .sts_lo(), .sts_hi(), .sts_gain(), .sts_busy(),
        .s_valid(exposed.valid), .s_sof(exposed.sof), .s_eol(exposed.eol),
        .s_r(exposed.r), .s_g(exposed.g), .s_b(exposed.b),
        .m_valid(contrast.valid), .m_sof(contrast.sof), .m_eol(contrast.eol),
        .m_r(contrast.r), .m_g(contrast.g), .m_b(contrast.b)
    );

    rgb_gamma_tone_curve #(.INIT_FILE("gamma_cartoon.hex")) tone_curve (
        .clk, .rst_n, .cfg_enable(!CAMERA), .cfg_link(1'b1), .cfg_swap(1'b0),
        .lut_we(1'b0), .lut_ch('0), .lut_addr('0), .lut_data('0),
        .sts_bank(), .sts_swap_pending(),
        .s_valid(contrast.valid), .s_sof(contrast.sof), .s_eol(contrast.eol),
        .s_r(contrast.r), .s_g(contrast.g), .s_b(contrast.b),
        .m_valid(toned.valid), .m_sof(toned.sof), .m_eol(toned.eol),
        .m_r(toned.r), .m_g(toned.g), .m_b(toned.b)
    );

    logic [7:0] tile_y, tile_rb;
    logic tile_ready;
    rgb_local_contrast #(.TX(TILES_X), .TY(TILES_Y), .XW(XW), .YW(YW),
                         .REGIONAL_CHROMA(REFERENCE_BALANCE && !CAMERA)) local_tone (
        .clk, .rst_n, .cfg_enable(1'b1), .cfg_height(HEIGHT),
        .cfg_tile_w(XW'(TILE_WIDTH)), .cfg_tile_h(YW'(TILE_HEIGHT)),
        .cfg_inv_tw(17'(65536 / TILE_WIDTH)), .cfg_inv_th(17'(65536 / TILE_HEIGHT)),
        .cfg_detail(CAMERA ? 6'd0 : 6'd6), .cfg_equal(CAMERA ? 6'd2 : 6'd4),
        .cfg_mid(8'd128), .cfg_limit(CAMERA ? 8'd6 : 8'd32),
        .sts_busy(),
        .s_valid(toned.valid), .s_sof(toned.sof), .s_eol(toned.eol),
        .s_r(toned.r), .s_g(toned.g), .s_b(toned.b),
        .m_valid(local_contrast.valid), .m_sof(local_contrast.sof), .m_eol(local_contrast.eol),
        .m_r(local_contrast.r), .m_g(local_contrast.g), .m_b(local_contrast.b),
        .tile_y_s4(tile_y), .tile_rb_s4(tile_rb), .tile_ready_s4(tile_ready)
    );

    rgb_saturation_balance #(.SHADOW_CHROMA(1)) saturation (
        .clk, .rst_n, .cfg_enable(!CAMERA), .cfg_manual(1'b0), .cfg_gain(16'h1000),
        .cfg_target_sat(8'd45), .cfg_gmin(16'h0c00), .cfg_gmax(16'h1800),
        .cfg_kmax(16'h2000), .cfg_vibrance(8'd32), .cfg_dark_shift(4'd6),
        .cfg_skin_protect(1'b1), .cfg_skin_keep(5'd8),
        .sts_gain(), .sts_mean_sat(), .sts_busy(),
        .s_valid(local_contrast.valid), .s_sof(local_contrast.sof), .s_eol(local_contrast.eol),
        .s_r(local_contrast.r), .s_g(local_contrast.g), .s_b(local_contrast.b),
        .m_valid(saturated.valid), .m_sof(saturated.sof), .m_eol(saturated.eol),
        .m_r(saturated.r), .m_g(saturated.g), .m_b(saturated.b)
    );

    logic [23:0] smoothing_input, surface_rgb, bilateral_rgb;
    if (REFERENCE_BALANCE && !CAMERA) begin : g_reference
        logic [23:0] base_rgb, graded_rgb, regional_offset;
        logic [7:0] luma_delay[6];
        logic [5:0] region_valid;
        // Gamma (2 clocks) and tile interpolation (4) put the two local
        // measurements alongside the delayed luminance of the same pixel.
        always_ff @(posedge clk) begin
            logic [15:0] y;
            y = 16'd77*contrast.r + 16'd150*contrast.g + 16'd29*contrast.b + 16'd128;
            luma_delay[0] <= y[15:8];
            for (int i=1; i<6; i++) luma_delay[i] <= luma_delay[i-1];
        end
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) region_valid <= '0;
            else region_valid <= {region_valid[4:0],tile_ready};
        end
        // R-B is stored with a 128 bias. Cover [-16,+48] in eight
        // intervals, clamping only the coordinate at the endpoints.
        wire [8:0] rb_pos = tile_rb <= 112 ? 9'd0 : tile_rb >= 176 ? 9'd128 :
                            (({1'b0,tile_rb} - 9'd112) << 1);
        rgb_tetrahedral_lut #(.NX(17), .NY(17), .NZ(9),
                              .INIT_FILE("regional_balance.hex")) regional_transfer (
            .clk, .s_x({1'b0,luma_delay[5]}), .s_y({1'b0,tile_y}),
            .s_z(rb_pos), .m_offset(regional_offset)
        );
        rgb_reference_grade grade (
            .clk, .s_r(contrast.r), .s_g(contrast.g), .s_b(contrast.b), .m_rgb(base_rgb)
        );
        rgb_add_offset regional_color (
            .s_rgb(base_rgb), .s_offset(region_valid[5] ? regional_offset : 24'h808080),
            .m_rgb(graded_rgb)
        );

        // Select once per input SOF from stage 1's linked black estimate.
        // Keep that decision with the same frame across both spatial delays.
        // Each cursor advances on its OWN valid SOF, including back-to-back
        // frames. 128 slots cover the buffered rows and fixed pipeline clocks
        // even for one-pixel frames. Unwritten slots are never consumed.
        logic [127:0] profiles;
        logic [6:0] write_ptr, smoothing_ptr, output_ptr;
        logic input_profile, smoothing_profile, output_profile;
        wire next_profile = linked_pedestal >= 8'd12 ||
                            (linked_pedestal > 8'd6 && input_profile);
        wire smoothing_sof = saturated.valid && saturated.sof;
        wire output_sof = m_valid && m_sof;
        wire use_graded_input = smoothing_sof ? profiles[smoothing_ptr] : smoothing_profile;
        wire use_graded_output = output_sof ? profiles[output_ptr] : output_profile;
        always_ff @(posedge clk) begin
            if (s_valid && s_sof) profiles[write_ptr] <= next_profile;
        end
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                write_ptr <= '0;
                smoothing_ptr <= '0;
                output_ptr <= '0;
                input_profile <= 1'b0;
                smoothing_profile <= 1'b0;
                output_profile <= 1'b0;
            end else begin
                if (s_valid && s_sof) begin
                    write_ptr <= write_ptr + 1'b1;
                    input_profile <= next_profile;
                end
                if (smoothing_sof) begin
                    smoothing_profile <= profiles[smoothing_ptr];
                    smoothing_ptr <= smoothing_ptr + 1'b1;
                end
                if (output_sof) begin
                    output_profile <= profiles[output_ptr];
                    output_ptr <= output_ptr + 1'b1;
                end
            end
        end
        assign smoothing_input = use_graded_input ? graded_rgb : {saturated.r,saturated.g,saturated.b};
        assign {m_r,m_g,m_b} = use_graded_output ? bilateral_rgb : surface_rgb;
    end else begin : g_original
        assign smoothing_input = {saturated.r,saturated.g,saturated.b};
        assign {m_r,m_g,m_b} = CAMERA ? bilateral_rgb : surface_rgb;
    end

    rgb_edge_preserving_smoothing #(
        .MAX_W(FRAME_WIDTH), .XW(XW), .YW(YW), .N_PASS(3), .GREEN_SURFACES(GREEN_SURFACES)
    ) surface_smoothing (
        .clk, .rst_n, .cfg_enable(1'b1), .cfg_passes(CAMERA ? 3'd2 : 3'd3),
        .cfg_width(WIDTH), .cfg_height(HEIGHT), .cfg_range_shift(4'd3),
        .sts_overrun(),
        .s_valid(saturated.valid), .s_sof(saturated.sof), .s_eol(saturated.eol),
        .s_r(smoothing_input[23:16]), .s_g(smoothing_input[15:8]), .s_b(smoothing_input[7:0]),
        .m_valid, .m_sof, .m_eol,
        .m_r(surface_rgb[23:16]), .m_g(surface_rgb[15:8]), .m_b(surface_rgb[7:0]), .m_bilateral_rgb(bilateral_rgb)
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
