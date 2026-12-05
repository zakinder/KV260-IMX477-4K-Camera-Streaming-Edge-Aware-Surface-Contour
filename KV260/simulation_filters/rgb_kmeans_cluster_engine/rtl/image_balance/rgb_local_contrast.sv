//=============================================================================
// rgb_local_contrast.sv
// Local contrast / local tone equalisation for streaming RGB888 video.
// Place after rgb_gamma_tone_curve, before edge-preserving smoothing and
// k-means clustering.
//
// Idea (CLAHE-like, streaming friendly):
//   * Frame N: image split into TX x TY tiles (default 16 x 8). The mean
//     luma of every tile is measured (Y = (77R+150G+29B) >> 8).
//   * After EOF: tile means = sum / count (sequential divider),
//     smoothed with IIR against the previous frame, then published.
//   * Following frames: for every pixel the local mean m is bilinearly
//     interpolated from the 4 nearest tile centres (no block artefacts).
//       detail = ((Y - m) * cfg_detail) >> 4        local contrast boost
//       equal  = ((cfg_mid - m) * cfg_equal) >> 4   lift dark regions /
//                                                   tame bright regions
//       delta  = clamp(detail + equal, -cfg_limit, +cfg_limit)
//       out    = sat(in + delta)   on R, G, B (same delta -> hue kept)
//   cfg_detail = 0 and cfg_equal = 0 -> identity.
//
// Software registers (computed once per resolution):
//   cfg_tile_w = ceil(W / TX), cfg_tile_h = ceil(H / TY)
//   cfg_inv_tw = 65536 / cfg_tile_w, cfg_inv_th = 65536 / cfg_tile_h
// Pixel latency: six clocks. After EOF the divider scans a frozen statistics
// bank, concurrently with acquisition into the other bank. At SOF the most
// recent complete tile map is latched for the whole frame. If a frame is
// shorter than the solver interval, its samples are still transmitted but
// the solver may skip that frame's statistics.
//=============================================================================
module rgb_local_contrast #(
    parameter int DW = 8,
    parameter int TX = 16,
    parameter int TY = 8,
    parameter int XW = 13,
    parameter int YW = 13,
    parameter int SW = 32,                 // tile sum width
    parameter int IIR_SHIFT = 1
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,
    input  logic [XW-1:0] cfg_tile_w,
    input  logic [YW-1:0] cfg_tile_h,
    input  logic [YW-1:0] cfg_height,     // active lines (frame end detect)
    input  logic [16:0]   cfg_inv_tw,
    input  logic [16:0]   cfg_inv_th,
    input  logic [5:0]    cfg_detail,     // 0..63, 16 = 1.0  (e.g. 6)
    input  logic [5:0]    cfg_equal,      // 0..63, 16 = 1.0  (e.g. 4)
    input  logic [DW-1:0] cfg_mid,        // e.g. 128
    input  logic [DW-1:0] cfg_limit,      // e.g. 32
    // status
    output logic          sts_busy,
    // video
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b
);
    localparam int NT  = TX * TY;
    localparam int TXW = TX < 2 ? 1 : $clog2(TX);
    localparam int TYW = TY < 2 ? 1 : $clog2(TY);
    localparam int TW = NT < 2 ? 1 : $clog2(NT);
    localparam int MAXV = (1 << DW) - 1;

    //------------------------------------------------------------------
    // Position counters
    //------------------------------------------------------------------
    logic [XW-1:0] col; logic [YW-1:0] row;
    wire  [XW-1:0] x = s_sof ? '0 : col;
    wire  [YW-1:0] y = s_sof ? '0 : row;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin col <= '0; row <= '0; end
        else if (s_valid) begin
            if (s_eol) begin col <= '0; row <= y + 1'b1; end else begin col <= x + 1'b1; row <= y; end
        end

    logic [DW+8:0] yacc; logic [DW-1:0] luma;
    assign yacc = 77*s_r + 150*s_g + 29*s_b;
    assign luma = yacc[DW+7:8];

    //------------------------------------------------------------------
    // Tile statistics (frame N)
    //------------------------------------------------------------------
    function automatic int unsigned clampi(input int unsigned v, input int unsigned mx);
        return (v > mx) ? mx : v;
    endfunction
    logic [XW+16:0] px_x; logic [YW+16:0] px_y;
    assign px_x = x * cfg_inv_tw;
    assign px_y = y * cfg_inv_th;
    wire [TXW-1:0] stx = TXW'(clampi(px_x >> 16, TX-1));
    wire [TYW-1:0] sty = TYW'(clampi(px_y >> 16, TY-1));
    wire [TW-1:0] sti = TW'(sty * TX + stx);

    logic [SW-1:0] tsum [2][NT];
    logic [23:0] tcnt [2][NT];
    logic [NT-1:0] present [2];
    logic write_bank, mean_bank;
    typedef enum logic [1:0] {S_IDLE, S_DIV, S_NEXT} st_t;
    st_t st;
    logic [TW-1:0] ti;
    wire frame_end = s_valid && s_eol && y == cfg_height - 1'b1;
    wire snapshot = frame_end && st == S_IDLE;

    always_ff @(posedge clk) begin
        if (s_valid) begin
            tsum[write_bank][sti] <= present[write_bank][sti] ? tsum[write_bank][sti] + luma : SW'(luma);
            tcnt[write_bank][sti] <= present[write_bank][sti] ? tcnt[write_bank][sti] + 1'b1 : 24'd1;
        end
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            write_bank <= 0; present[0] <= '0; present[1] <= '0;
        end else if (s_valid) begin
            present[write_bank][sti] <= 1'b1;
            if (snapshot) begin
                write_bank <= !write_bank;
                present[!write_bank] <= '0;
            end else if (frame_end) present[write_bank] <= '0;
        end
    end

    // A scan writes an inactive estimate bank. Each accepted SOF captures
    // the last complete estimate, so late solver updates cannot tear a frame.
    logic [DW-1:0] estimates [2][NT];
    logic [DW-1:0] mean_act [NT];
    logic first_upd;
    logic [SW-1:0] num, quo; logic [24:0] rem; logic [23:0] den;
    logic [5:0]    cnt;

    task automatic load_div(input logic [TW-1:0] i);
        num <= present[!write_bank][i] ? tsum[!write_bank][i] : '0;
        den <= present[!write_bank][i] ? tcnt[!write_bank][i] : 24'd1;
        rem <= '0; quo <= '0; cnt <= 6'(SW);
    endtask

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; ti <= '0; first_upd <= 1'b1; mean_bank <= 1'b0;
            num <= '0; quo <= '0; rem <= '0; den <= '0; cnt <= '0;
        end else begin
            case (st)
              S_IDLE: if (frame_end) begin ti <= '0; st <= S_DIV; end
              S_DIV:  begin
                          if (cnt == 0) load_div(ti);      // first cycle: load
                          else begin
                              logic [24:0] r2; logic [SW-1:0] q2;
                              r2 = {rem[23:0], num[SW-1]};
                              if (r2 >= {1'b0,den}) begin rem <= r2 - {1'b0,den}; q2 = {quo[SW-2:0],1'b1}; end
                              else                  begin rem <= r2;              q2 = {quo[SW-2:0],1'b0}; end
                              num <= num << 1; quo <= q2; cnt <= cnt - 1'b1;
                              if (cnt == 1) begin
                                  logic [DW-1:0] mv; logic signed [DW+1:0] d;
                                  mv = (q2 > MAXV) ? DW'(MAXV) : q2[DW-1:0];
                                  d  = $signed({2'b0,mv}) - $signed({2'b0,estimates[!mean_bank][ti]});
                                  estimates[mean_bank][ti] <= first_upd ? mv
                                      : DW'($signed({2'b0,estimates[!mean_bank][ti]}) + (d >>> IIR_SHIFT));
                                  st <= S_NEXT;
                              end
                          end
                      end
              S_NEXT: begin
                          cnt <= '0;
                          if (ti == NT-1) begin ti <= '0; st <= S_IDLE; first_upd <= 1'b0; mean_bank <= !mean_bank; end
                          else begin ti <= ti + 1'b1; st <= S_DIV; end
                      end
            endcase
        end
    end
    assign sts_busy = (st != S_IDLE);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < NT; i++) mean_act[i] <= DW'(128);
        end else if (s_valid && s_sof && !first_upd) begin
            for (int i = 0; i < NT; i++) mean_act[i] <= estimates[!mean_bank][i];
        end
    end

    //------------------------------------------------------------------
    // Apply: stage 1 - interpolation coordinates (tile-centre grid)
    //------------------------------------------------------------------
    // centre-relative position: xc = x - tile_w/2 (clamped at 0)
    logic [XW-1:0] xc; logic [YW-1:0] yc;
    assign xc = (x > (cfg_tile_w >> 1)) ? x - (cfg_tile_w >> 1) : '0;
    assign yc = (y > (cfg_tile_h >> 1)) ? y - (cfg_tile_h >> 1) : '0;
    logic [XW+16:0] ux; logic [YW+16:0] uy;
    assign ux = xc * cfg_inv_tw;
    assign uy = yc * cfg_inv_th;

    logic [TXW-1:0] ix0, ix1; logic [TYW-1:0] iy0, iy1; logic [7:0] fx, fy;
    logic [DW-1:0]  p1r, p1g, p1b, l1;
    always_ff @(posedge clk) begin
        int unsigned ixi, iyi;
        ixi = ux >> 16; iyi = uy >> 16;
        if (ixi >= TX-1) begin ix0 <= TXW'(TX-1); ix1 <= TXW'(TX-1); fx <= 8'd0; end
        else begin ix0 <= TXW'(ixi); ix1 <= TXW'(ixi+1); fx <= ux[15:8]; end
        if (iyi >= TY-1) begin iy0 <= TYW'(TY-1); iy1 <= TYW'(TY-1); fy <= 8'd0; end
        else begin iy0 <= TYW'(iyi); iy1 <= TYW'(iyi+1); fy <= uy[15:8]; end
        p1r <= s_r; p1g <= s_g; p1b <= s_b; l1 <= luma;
    end
    // stage 2 - fetch 4 tile means
    logic [DW-1:0] m00, m01, m10, m11, p2r, p2g, p2b, l2; logic [7:0] fx2, fy2;
    always_ff @(posedge clk) begin
        m00 <= mean_act[iy0 * TX + ix0]; m01 <= mean_act[iy0 * TX + ix1];
        m10 <= mean_act[iy1 * TX + ix0]; m11 <= mean_act[iy1 * TX + ix1];
        fx2 <= fx; fy2 <= fy; p2r <= p1r; p2g <= p1g; p2b <= p1b; l2 <= l1;
    end
    // stage 3 - horizontal interpolation
    logic [DW+8:0] top, bot; logic [7:0] fy3; logic [DW-1:0] p3r, p3g, p3b, l3;
    always_ff @(posedge clk) begin
        top <= m00 * (9'd256 - fx2) + m01 * fx2;
        bot <= m10 * (9'd256 - fx2) + m11 * fx2;
        fy3 <= fy2; p3r <= p2r; p3g <= p2g; p3b <= p2b; l3 <= l2;
    end
    // stage 4 - vertical interpolation -> local mean
    logic [DW-1:0] lm, p4r, p4g, p4b, l4;
    always_ff @(posedge clk) begin
        logic [DW+17:0] t;
        t = top * (9'd256 - fy3) + bot * fy3 + (1 << 15);
        lm <= t[DW+15:16];
        p4r <= p3r; p4g <= p3g; p4b <= p3b; l4 <= l3;
    end
    // stage 5 - delta
    logic signed [DW+1:0] dl; logic [DW-1:0] p5r, p5g, p5b;
    always_ff @(posedge clk) begin
        logic signed [DW+8:0] det, eq, s;
        det = (($signed({1'b0,l4}) - $signed({1'b0,lm})) * $signed({1'b0,cfg_detail})) >>> 4;
        eq  = (($signed({1'b0,cfg_mid}) - $signed({1'b0,lm})) * $signed({1'b0,cfg_equal})) >>> 4;
        s   = det + eq;
        if (s >  $signed({1'b0,cfg_limit})) s =  $signed({1'b0,cfg_limit});
        if (s < -$signed({1'b0,cfg_limit})) s = -$signed({1'b0,cfg_limit});
        dl <= (DW+2)'(s); p5r <= p4r; p5g <= p4g; p5b <= p4b;
    end
    // stage 6 - add + saturate
    function automatic logic [DW-1:0] addsat(input logic [DW-1:0] p, input logic signed [DW+1:0] d);
        logic signed [DW+2:0] t; t = $signed({3'b0,p}) + d;
        return (t < 0) ? '0 : (t > MAXV) ? DW'(MAXV) : t[DW-1:0];
    endfunction
    logic [5:0] v, sf, el, en;
    always_ff @(posedge clk) begin
        m_r <= en[4] ? addsat(p5r, dl) : p5r;
        m_g <= en[4] ? addsat(p5g, dl) : p5g;
        m_b <= en[4] ? addsat(p5b, dl) : p5b;
    end
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin v <= '0; sf <= '0; el <= '0; en <= '0; end
        else begin
            v  <= {v[4:0],  s_valid};
            sf <= {sf[4:0], s_valid & s_sof};
            el <= {el[4:0], s_valid & s_eol};
            en <= {en[4:0], cfg_enable};
        end
    assign m_valid = v[5]; assign m_sof = sf[5]; assign m_eol = el[5];
endmodule
