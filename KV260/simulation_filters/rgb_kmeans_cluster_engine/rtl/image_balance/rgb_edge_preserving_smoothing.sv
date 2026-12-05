//=============================================================================
// rgb_edge_preserving_smoothing.sv
// Edge-preserving smoothing (iterated 3x3 bilateral filter) for streaming
// RGB888 video. Place directly before rgb_kmeans_cluster_engine: it
// flattens texture (skin pores, fabric, noise) into smooth colour areas
// while keeping object edges sharp - the key step for a cartoon look.
//
// rgb_edge_preserving_smoothing : top, N_PASS cascaded passes, each pass
//                                 can be bypassed at run time (cfg_passes)
// rgb_bilateral3x3_pass         : one 3x3 bilateral pass
//
// Bilateral pass (per pixel, 3x3 window, borders replicated):
//   spatial weight ws : corner 1, edge 2, centre 4
//   range weight  wr  : 16 - (|dR|+|dG|+|dB|) >> cfg_range_shift, min 0
//                       (neighbours of a different colour -> weight 0,
//                        so edges are not blurred)
//   out = sum(ws*wr*p) / sum(ws*wr)
// Iterating 3x3 passes approximates a large bilateral / mean-shift filter
// (2 passes ~ 5x5, 3 passes ~ 7x7) at low cost.
//
// Each pass uses the same four-bank window as the bad-pixel stage.
// Packed lines, back-to-back frames and gaps are accepted, and the last
// row is emitted even if no further input is driven.
//=============================================================================
module rgb_edge_preserving_smoothing #(
    parameter int DW     = 8,
    parameter int MAX_W  = 4096,
    parameter int XW     = $clog2(MAX_W+2),
    parameter int YW     = 13,
    parameter int N_PASS = 3,
    parameter bit GREEN_SURFACES = 0
)(
    input  logic          clk,
    input  logic          rst_n,
    input  logic          cfg_enable,
    input  logic [2:0]    cfg_passes,        // active passes 0..N_PASS (others bypass)
    input  logic [XW-1:0] cfg_width,
    input  logic [YW-1:0] cfg_height,
    input  logic [3:0]    cfg_range_shift,   // e.g. 3 : weight 0 at colour distance >= 128
    output logic          sts_overrun,
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b,
    output logic [3*DW-1:0] m_bilateral_rgb
);
    logic          v [N_PASS+1], sf [N_PASS+1], el [N_PASS+1];
    logic [DW-1:0] r [N_PASS+1], g [N_PASS+1], b [N_PASS+1];
    logic [3*DW-1:0] bilateral [N_PASS];
    logic [N_PASS-1:0] ovr;
    assign v[0] = s_valid; assign sf[0] = s_sof; assign el[0] = s_eol;
    assign r[0] = s_r; assign g[0] = s_g; assign b[0] = s_b;
    for (genvar i = 0; i < N_PASS; i++) begin : g_pass
        rgb_bilateral3x3_pass #(.DW(DW), .MAX_W(MAX_W), .XW(XW), .YW(YW),
            .GREEN_SURFACES(GREEN_SURFACES && i == N_PASS-1)) u_pass (
            .clk, .rst_n,
            .cfg_enable(cfg_enable && (cfg_passes > i)),
            .cfg_width, .cfg_height, .cfg_range_shift,
            .sts_overrun(ovr[i]),
            .s_valid(v[i]), .s_sof(sf[i]), .s_eol(el[i]), .s_r(r[i]), .s_g(g[i]), .s_b(b[i]),
            .m_valid(v[i+1]), .m_sof(sf[i+1]), .m_eol(el[i+1]), .m_r(r[i+1]), .m_g(g[i+1]), .m_b(b[i+1]),
            .m_bilateral_rgb(bilateral[i]));
    end
    assign m_valid = v[N_PASS]; assign m_sof = sf[N_PASS]; assign m_eol = el[N_PASS];
    assign m_r = r[N_PASS]; assign m_g = g[N_PASS]; assign m_b = b[N_PASS];
    assign sts_overrun = |ovr;
    assign m_bilateral_rgb = bilateral[N_PASS-1];
endmodule

//=============================================================================
// One 3x3 bilateral pass (line-buffer / flush architecture shared with
// rgb_bad_pixel_correction_noise_reduction).
//=============================================================================
module rgb_bilateral3x3_pass #(
    parameter int DW    = 8,
    parameter int MAX_W = 4096,
    parameter int XW    = $clog2(MAX_W+2),
    parameter int YW    = 13,
    parameter bit GREEN_SURFACES = 0
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,        // 0 = pass through (same latency)
    input  logic [XW-1:0] cfg_width,
    input  logic [YW-1:0] cfg_height,
    input  logic [3:0]    cfg_range_shift,   // range weight = 16 - (colour_dist >> shift)
    // status
    output logic          sts_overrun,
    // video in
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    // video out
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b,
    output logic [3*DW-1:0] m_bilateral_rgb
);
    localparam int PW = 3*DW;
    typedef logic [PW-1:0] px_t;

    logic s1_v, s1_sof, s1_eol;
    px_t w [9];
    rgb_window3x3 #(.DW(DW), .MAX_W(MAX_W), .XW(XW), .YW(YW)) window (
        .clk, .rst_n, .cfg_width, .cfg_height, .s_valid, .s_sof, .s_eol,
        .s_r, .s_g, .s_b, .m_valid(s1_v), .m_sof(s1_sof), .m_eol(s1_eol),
        .sts_overrun, .w
    );

    //------------------------------------------------------------------
    // Bilateral weights
    //   spatial : corner 1, edge 2, centre 4
    //   range   : wr = max(0, 16 - (|dR|+|dG|+|dB|) >> cfg_range_shift)
    //   out_c   = sum(ws*wr*p_c) / sum(ws*wr)   (reciprocal ROM, Q0.16)
    //------------------------------------------------------------------
    localparam int WS [9] = '{1,2,1, 2,4,2, 1,2,1};
    logic [16:0] recip [0:256];
    initial begin recip[0] = 17'd0; for (int i = 1; i <= 256; i++) recip[i] = 17'((65536 + i/2) / i); end

    function automatic logic [DW-1:0] ch(input px_t p, input int c); return p[PW-1-c*DW -: DW]; endfunction

    // Confidence ramps (Q3) for the RGB888 camera profile. Each signed
    // channel difference needs a guard bit before applying the thresholds.
    function automatic int min_i(input int a, b);
        return a < b ? a : b;
    endfunction
    function automatic logic [3:0] surface_weight(input px_t pixel);
        int r, g, b, weight;
        r = int'(ch(pixel,0)); g = int'(ch(pixel,1)); b = int'(ch(pixel,2));
        weight = min_i(8, min_i(22-(r-g), 20+(r-g)));
        weight = min_i(weight, min_i(56-(g-b), 10+(g-b)));
        weight = min_i(weight, min_i(g-4, 252-g));
        return weight > 0 ? 4'(weight) : 4'd0;
    endfunction

    logic [8:0] s2_surface_votes;
    logic s3_surface, s4_surface;
    // stage 2: weights
    logic [8:0] s2_w [9];                 // ws*wr  (<= 64)
    px_t        s2_p [9];
    logic s2_v, s2_sof, s2_eol;
    always_ff @(posedge clk) begin
        for (int i = 0; i < 9; i++) begin
            logic [DW+1:0] d; logic [DW+1:0] q; logic [4:0] wr;
            d = 0;
            for (int c = 0; c < 3; c++)
                d += (ch(w[i],c) > ch(w[4],c)) ? ch(w[i],c) - ch(w[4],c) : ch(w[4],c) - ch(w[i],c);
            s2_surface_votes[i] <= GREEN_SURFACES && d <= 48 && surface_weight(w[i]) >= 4 &&
                                   (ch(w[i],0) > ch(w[i],2) || ch(w[i],1) > ch(w[i],2));
            q  = d >> cfg_range_shift;
            wr = (q >= 16) ? 5'd0 : 5'(16 - q);
            s2_w[i] <= 9'(WS[i] * wr);
            s2_p[i] <= w[i];
        end
    end
    // stage 3: weighted sums
    logic [DW+9:0] s3_sum [3]; logic [8:0] s3_wt; px_t s3_c;
    logic s3_v, s3_sof, s3_eol;
    always_ff @(posedge clk) begin
        logic [8:0] wt; wt = 0;
        for (int i = 0; i < 9; i++) wt += s2_w[i];
        s3_surface <= $countones(s2_surface_votes) >= 5;
        s3_wt <= wt; s3_c <= s2_p[4];
        for (int c = 0; c < 3; c++) begin
            logic [DW+9:0] acc; acc = 0;
            for (int i = 0; i < 9; i++) acc += s2_w[i] * ch(s2_p[i], c);
            s3_sum[c] <= acc;
        end
    end
    logic [DW-1:0] r4, g4, b4;
    logic v4, sf4, el4;
    // stage 4: divide by reciprocal, bypass mux
    always_ff @(posedge clk) begin
        logic [DW+27:0] p; logic [DW-1:0] res [3];
        for (int c = 0; c < 3; c++) begin
            p = s3_sum[c] * recip[s3_wt] + (1 << 15);
            res[c] = (p[DW+27:16] > (1<<DW)-1) ? {DW{1'b1}} : p[DW+15:16];
            if (!cfg_enable || s3_wt == 0) res[c] = ch(s3_c, c);
        end
        r4 <= res[0]; g4 <= res[1]; b4 <= res[2];
        s4_surface <= s3_surface && cfg_enable;
    end

    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) {s2_v,s2_sof,s2_eol,s3_v,s3_sof,s3_eol,v4,sf4,el4} <= '0;
        else begin
            {s2_v,s2_sof,s2_eol}  <= {s1_v,s1_sof,s1_eol};
            {s3_v,s3_sof,s3_eol}  <= {s2_v,s2_sof,s2_eol};
            {v4,sf4,el4} <= {s3_v,s3_sof,s3_eol};
        end
    if (GREEN_SURFACES && DW == 8) begin : g_surface_order
        // RGB888 plus two codes fits in 9 bits; the Q3 product fits in 12.
        function automatic logic [8:0] correction(input logic [7:0] high_ch, low_ch,
                                                  input logic [3:0] confidence);
            logic [8:0] top, gap;
            logic [11:0] scaled;
            top = {1'b0,high_ch} + 9'd2;
            gap = top > {1'b0,low_ch} ? top - {1'b0,low_ch} : 9'd0;
            scaled = gap * confidence + 12'd4;
            return scaled[11:3];
        endfunction

        // Align the pre-projection color with the registered surface correction.
        px_t bilateral5;
        always_ff @(posedge clk) begin
            bilateral5 <= {r4,g4,b4};
            m_bilateral_rgb <= bilateral5;
        end
        logic [7:0] r5, g5, b5;
        logic [3:0] weight5;
        logic v5, sf5, el5;
        // Redistribute the R-G crossing at approximately constant luma, then
        // use the corrected red as the blue ceiling on the following clock.
        always_ff @(posedge clk) begin
            logic [3:0] weight;
            logic [8:0] delta, green_up, red_down, green_sum, blue_down;
            weight = s4_surface ? surface_weight({r4,g4,b4}) : 4'd0;
            delta = correction(r4, g4, weight);
            green_up = (delta + 9'd1) / 9'd3;
            red_down = delta - green_up;
            green_sum = {1'b0,g4} + green_up;
            r5 <= {1'b0,r4} > red_down ? r4 - red_down[7:0] : 8'd0;
            g5 <= green_sum[8] ? 8'hff : green_sum[7:0];
            b5 <= b4;
            weight5 <= weight;

            blue_down = correction(b5, r5, weight5);
            m_r <= r5;
            m_g <= g5;
            m_b <= {1'b0,b5} > blue_down ? b5 - blue_down[7:0] : 8'd0;
        end
        always_ff @(posedge clk or negedge rst_n)
            if (!rst_n) {m_valid,m_sof,m_eol,v5,sf5,el5} <= '0;
            else        {m_valid,m_sof,m_eol,v5,sf5,el5} <= {v5,sf5,el5,v4,sf4,el4};
    end else begin : g_standard_output
        assign {m_r,m_g,m_b} = {r4,g4,b4};
        assign m_bilateral_rgb = {r4,g4,b4};
        assign {m_valid,m_sof,m_eol} = {v4,sf4,el4};
    end
endmodule
