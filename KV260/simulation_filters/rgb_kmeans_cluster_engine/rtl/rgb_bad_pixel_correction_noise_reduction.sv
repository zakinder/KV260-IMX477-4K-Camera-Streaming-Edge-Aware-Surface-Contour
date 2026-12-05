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
    parameter int YW    = 13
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

    logic [1:0] write_bank, centre_bank;
    logic [XW-1:0] write_x, read_x;
    logic [YW-1:0] write_y;
    logic [3:0] first_row, last_row;
    wire [1:0] above_bank = centre_bank - 2'd1;
    wire [1:0] below_bank = centre_bank + 2'd1;
    wire read_column = centre_bank != write_bank &&
                       (last_row[centre_bank] || below_bank != write_bank);
    wire last_column = read_x == cfg_width - 1'b1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            write_x <= '0;
            write_y <= '0;
            write_bank <= '0;
            first_row <= '0;
            last_row <= '0;
            sts_overrun <= 1'b0;
        end else if (s_valid) begin
            // Legal streams have one SOF on the first sample and EOL on
            // every last column. Data gaps never advance these counters.
            if ((s_eol != (write_x == cfg_width - 1'b1)) ||
                (s_sof != (write_x == 0 && write_y == 0)) ||
                (read_column && !first_row[centre_bank] && write_bank == above_bank))
                sts_overrun <= 1'b1;
            if (write_x == cfg_width - 1'b1) begin
                first_row[write_bank] <= (write_y == 0);
                last_row[write_bank] <= (write_y == cfg_height - 1'b1);
                write_y <= (write_y == cfg_height - 1'b1) ? '0 : write_y + 1'b1;
                write_x <= '0;
                write_bank <= write_bank + 2'd1;
            end else write_x <= write_x + 1'b1;
        end
    end

    px_t read_data [4];
    for (genvar bank = 0; bank < 4; bank++) begin : line_ram
        px_t memory [MAX_W];
        always_ff @(posedge clk) begin
            if (s_valid && write_bank == bank)
                memory[write_x] <= {s_r, s_g, s_b};
            if (read_column)
                read_data[bank] <= memory[read_x];
        end
    end

    // Delay row-bank selectors and tags alongside the synchronous RAM data.
    logic q_valid, q_first, q_first_row, q_last;
    logic [1:0] q_top, q_mid, q_bottom;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            read_x <= '0;
            centre_bank <= '0;
            q_valid <= 1'b0;
            q_first <= 1'b0;
            q_first_row <= 1'b0;
            q_last <= 1'b0;
        end else begin
            q_valid <= read_column;
            if (read_column) begin
                q_first <= read_x == 0;
                q_first_row <= first_row[centre_bank];
                q_last <= last_column;
                if (last_column) begin
                    read_x <= '0;
                    centre_bank <= below_bank;
                end else read_x <= read_x + 1'b1;
            end
        end
    end
    always_ff @(posedge clk) begin
        q_top <= first_row[centre_bank] ? centre_bank : above_bank;
        q_mid <= centre_bank;
        q_bottom <= last_row[centre_bank] ? centre_bank : below_bank;
    end

    // A new column is the right neighbour of the previous one. Emit the
    // replicated right edge on the cycle after EOL, which can also accept
    // the first column of the next row. This includes single-column rows.
    px_t next_col [3], centre_col [3], left_col [3];
    assign next_col[0] = read_data[q_top];
    assign next_col[1] = read_data[q_mid];
    assign next_col[2] = read_data[q_bottom];
    logic emit_last, centre_first, centre_sof;
    logic s1_v, s1_sof, s1_eol;
    px_t w [9];
    wire emit_window = emit_last || (q_valid && !q_first);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            emit_last <= 1'b0;
            centre_first <= 1'b0;
            centre_sof <= 1'b0;
            {s1_v,s1_sof,s1_eol} <= '0;
        end else begin
            emit_last <= q_valid && q_last;
            if (q_valid) begin
                centre_first <= q_first;
                centre_sof <= q_first && q_first_row;
            end
            s1_v <= emit_window;
            s1_sof <= emit_window && centre_sof;
            s1_eol <= emit_last;
        end
    end
    always_ff @(posedge clk) begin
        for (int r=0; r<3; r++) begin
            if (q_valid) begin
                left_col[r] <= centre_col[r];
                centre_col[r] <= next_col[r];
            end
            if (emit_window) begin
                w[3*r]   <= centre_first ? centre_col[r] : left_col[r];
                w[3*r+1] <= centre_col[r];
                w[3*r+2] <= emit_last ? centre_col[r] : next_col[r];
            end
        end
    end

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
            logic [DW+3:0] sum; logic [3:0] cnt; logic [DW-1:0] d;
            sum = {s2_c[ch], 1'b0}; cnt = 4'd2;                     // centre weight 2
            for (int i = 0; i < 8; i++) begin
                d = (s2_n[ch][i] > s2_c[ch]) ? s2_n[ch][i] - s2_c[ch] : s2_c[ch] - s2_n[ch][i];
                if (d <= cfg_nr_th) begin sum = sum + s2_n[ch][i]; cnt = cnt + 1'b1; end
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
