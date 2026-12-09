//=============================================================================
// rgb_bad_pixel_correction_noise_reduction.sv
// 3x3 bad (defective / hot / dead) pixel correction + edge-preserving noise
// reduction for streaming RGB888 video. Place after black level removal and
// before rgb_colour_balance in the pre-clustering chain.
//
// Per channel, on a 3x3 window (borders replicated):
//   1. Bad pixel correction (DPC):
//        nmax/nmin = max/min of the 8 neighbours
//        if  c > nmax + cfg_dpc_th  ->  c = nmax      (hot pixel)
//        if  c < nmin - cfg_dpc_th  ->  c = nmin      (dead pixel)
//   2. Noise reduction (sigma / edge-preserving mean):
//        average of the corrected centre (weight 2) and every neighbour
//        with |n - c| <= cfg_nr_th. Neighbours across an edge differ by
//        more than the threshold and are excluded, so edges stay sharp.
//        out = c + ((avg - c) * cfg_nr_strength) >> 4   (strength 0..16)
//
// Four circular, synchronous line RAMs decouple input writes from window
// reads. Once the next row is complete, the centre row can be read without
// looking ahead on the input bus. The final row uses itself as the bottom
// neighbour and drains without additional input. Contiguous frames/lines
// and arbitrary valid gaps are supported at one input pixel per clock.
// Configure fixed, positive raster dimensions with width <= MAX_W.
//=============================================================================
module rgb_bad_pixel_correction_noise_reduction #(
    parameter int DW    = 8,
    parameter int MAX_W = 4096,
    parameter int XW    = $clog2(MAX_W+2),
    parameter int YW    = 13,
    parameter bit JOINT_RGB = 0
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,        // 0 = pass through (same latency)
    input  logic          cfg_dpc_en,
    input  logic          cfg_nr_en,
    input  logic [XW-1:0] cfg_width,         // active pixels per line
    input  logic [YW-1:0] cfg_height,        // active lines per frame
    input  logic [DW-1:0] cfg_dpc_th,        // e.g. 40
    input  logic [DW-1:0] cfg_nr_th,         // e.g. 12
    input  logic [4:0]    cfg_nr_strength,   // 0..16 (16 = full filter)
    // status
    output logic          sts_overrun,       // sticky: input geometry or buffer overrun
    output logic [31:0]   sts_bad_pixels,    // corrected pixels in last frame
    // video in
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    // video out
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b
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
    // Per-channel processing
    //------------------------------------------------------------------
    // reciprocal of count (2..10) in Q0.12
    function automatic logic [12:0] recip(input logic [3:0] n);
        case (n) 4'd2: return 13'd2048; 4'd3: return 13'd1365; 4'd4: return 13'd1024;
                 4'd5: return 13'd819;  4'd6: return 13'd683;  4'd7: return 13'd585;
                 4'd8: return 13'd512;  4'd9: return 13'd455;  default: return 13'd410; endcase
    endfunction

    // stage 2: DPC ; stage 3: sigma sum ; stage 4: divide + blend
    logic [DW-1:0] s2_c [3]; logic [DW-1:0] s2_n [3][8]; logic [DW-1:0] s2_o [3];
    logic [2:0]    s2_bad;
    logic [DW+3:0] s3_sum [3]; logic [3:0] s3_cnt [3]; logic [DW-1:0] s3_c [3]; logic [DW-1:0] s3_o [3];
    logic s2_v,s2_sof,s2_eol,s3_v,s3_sof,s3_eol;

    // Share one admission decision across channels to avoid constructing
    // a pixel from different sides of a chromatic boundary.
    logic [2:0] within_range [8];
    always_comb begin
        for (int i = 0; i < 8; i++)
            for (int ch = 0; ch < 3; ch++) begin
                logic [DW-1:0] a, b;
                a = s2_n[ch][i]; b = s2_c[ch];
                within_range[i][ch] = ((a > b) ? a-b : b-a) <= cfg_nr_th;
            end
    end

    always_ff @(posedge clk) begin
        for (int ch = 0; ch < 3; ch++) begin
            logic [DW-1:0] nb [8]; logic [DW-1:0] c, mx, mn;
            int k; k = 0;
            for (int i = 0; i < 9; i++) if (i != 4) begin nb[k] = w[i][PW-1-ch*DW -: DW]; k++; end
            c = w[4][PW-1-ch*DW -: DW];
            mx = nb[0]; mn = nb[0];
            for (int i = 1; i < 8; i++) begin if (nb[i] > mx) mx = nb[i]; if (nb[i] < mn) mn = nb[i]; end
            s2_o[ch] <= c; s2_n[ch] <= nb; s2_bad[ch] <= 1'b0; s2_c[ch] <= c;
            if (cfg_enable && cfg_dpc_en) begin
                if ({1'b0,c} > {1'b0,mx} + cfg_dpc_th)            begin s2_c[ch] <= mx; s2_bad[ch] <= 1'b1; end
                else if ({1'b0,c} + cfg_dpc_th < {1'b0,mn})       begin s2_c[ch] <= mn; s2_bad[ch] <= 1'b1; end
            end
        end
        for (int ch = 0; ch < 3; ch++) begin
            logic [DW+3:0] sum; logic [3:0] cnt;
            sum = {s2_c[ch], 1'b0}; cnt = 4'd2;                     // centre weight 2
            for (int i = 0; i < 8; i++) begin
                if (JOINT_RGB ? (&within_range[i]) : within_range[i][ch]) begin sum = sum + s2_n[ch][i]; cnt = cnt + 1'b1; end
            end
            s3_sum[ch] <= sum; s3_cnt[ch] <= cnt; s3_c[ch] <= s2_c[ch]; s3_o[ch] <= s2_o[ch];
        end
        for (int ch = 0; ch < 3; ch++) begin
            logic [DW+16:0] p; logic [DW-1:0] avg, res;
            logic signed [DW+1:0] dlt; logic signed [DW+6:0] bl;
            p   = s3_sum[ch] * recip(s3_cnt[ch]) + 13'd2048;
            avg = p[DW+11:12];
            dlt = $signed({2'b0,avg}) - $signed({2'b0,s3_c[ch]});
            bl  = (dlt * $signed({1'b0,cfg_nr_strength})) >>> 4;
            res = DW'($signed({2'b0,s3_c[ch]}) + bl);
            if (!cfg_enable)     res = s3_o[ch];
            else if (!cfg_nr_en) res = s3_c[ch];
            case (ch) 0: m_r <= res; 1: m_g <= res; default: m_b <= res; endcase
        end
    end

    // valid / sync pipeline + bad-pixel counter
    logic [31:0] bad_cnt;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            {s2_v,s2_sof,s2_eol,s3_v,s3_sof,s3_eol,m_valid,m_sof,m_eol} <= '0;
            bad_cnt <= '0; sts_bad_pixels <= '0;
        end else begin
            {s2_v,s2_sof,s2_eol} <= {s1_v,s1_sof,s1_eol};
            {s3_v,s3_sof,s3_eol} <= {s2_v,s2_sof,s2_eol};
            {m_valid,m_sof,m_eol} <= {s3_v,s3_sof,s3_eol};
            if (s2_v) begin
                if (s2_sof) begin sts_bad_pixels <= bad_cnt; bad_cnt <= 32'(|s2_bad); end
                else bad_cnt <= bad_cnt + (|s2_bad);
            end
        end
    end
endmodule
