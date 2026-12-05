//=============================================================================
// rgb_contrast_balance_histogram.sv
// Automatic contrast balance (histogram percentile stretch) for streaming
// RGB888 video. Place after exposure, before gamma / tone curve.
//
// Frame N: 256-bin luma histogram, Y = (77R + 150G + 29B) >> 8.
// During frame N+1, an upward scan of the completed frame finds
//     lo = first bin where cumulative >= 1 + (N >> LO_SHIFT)        (~0.5 % dark)
//     hi = first bin where cumulative >= N - (N >> HI_SHIFT)  (~0.5 % bright)
//   Robustness:
//     * span = hi - lo is forced >= cfg_min_span (flat / foggy / blank
//       scenes are not stretched into noise)
//     * gain = ((cfg_out_hi - cfg_out_lo) << GF) / span, clamped to cfg_gmax
//     * lo/hi are IIR smoothed (first frame direct) -> no flicker
//     * cfg_strength (0..16) blends between identity and full stretch
// At the first SOF after the solver finishes (normally N+2), use the same linear map on R, G and B (hue preserved):
//     out = sat( ((in - lo) * gain >> GF) + cfg_out_lo )
// Latency 3 clocks. Parameters latched at SOF.
// Separate histogram banks allow continuous active pixels across frame boundaries.
//=============================================================================
module rgb_contrast_balance_histogram #(
    parameter int DW        = 8,
    parameter int GF        = 12,
    parameter int GW        = 16,
    parameter int CW        = 24,
    parameter int LO_SHIFT  = 8,     // 1/256  ~0.4 %
    parameter int HI_SHIFT  = 8,
    parameter int IIR_SHIFT = 2
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,
    input  logic          cfg_manual,          // 1 = use cfg_lo / cfg_hi
    input  logic [DW-1:0] cfg_lo, cfg_hi,
    input  logic [DW-1:0] cfg_out_lo,          // e.g. 0
    input  logic [DW-1:0] cfg_out_hi,          // e.g. 255
    input  logic [DW-1:0] cfg_min_span,        // e.g. 64
    input  logic [GW-1:0] cfg_gmax,            // e.g. 0x3000 = 3.0
    input  logic [4:0]    cfg_strength,        // 0..16
    // status
    output logic [DW-1:0] sts_lo, sts_hi,      // measured percentiles
    output logic [GW-1:0] sts_gain,
    output logic          sts_busy,
    // video
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b
);
    localparam int NB = 1 << DW, MAXV = NB - 1;
    localparam logic [GW-1:0] ONE = GW'(1) << GF;

    logic [DW+8:0] yacc;  logic [DW-1:0] y;
    assign yacc = 77*s_r + 150*s_g + 29*s_b;
    assign y    = yacc[DW+7:8];

    //------------------------------------------------------------------
    // Histogram + pixel count
    //------------------------------------------------------------------
    typedef enum logic [1:0] {S_IDLE, S_SCAN, S_LOAD, S_DIV} st_t;
    st_t st;
    logic [DW-1:0] idx;
    logic [CW-1:0] hist [2][NB];
    logic [NB-1:0] present [2];
    logic [31:0] np;
    logic frame_seen, active;
    wire sof = s_valid && s_sof;
    wire rotate = sof && frame_seen && st == S_IDLE;
    wire write_bank = active ^ rotate;
    wire [CW-1:0] scan_bin = present[!active][idx] ? hist[!active][idx] : '0;

    // Mark only occupied bins. A new frame can reuse its bank immediately,
    // even while the other bank is scanned or the input has no blanking.
    always_ff @(posedge clk) begin
        if (s_valid)
            hist[write_bank][y] <= sof || !present[write_bank][y]
                                   ? CW'(1) : hist[write_bank][y] + 1'b1;
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            np <= '0; frame_seen <= 0; active <= 0;
            present[0] <= '0; present[1] <= '0;
        end else if (sof) begin
            np <= 1; frame_seen <= 1; active <= write_bank;
            present[write_bank] <= NB'(1) << y;
        end else if (s_valid) begin
            np <= np + 1'b1;
            present[write_bank][y] <= 1'b1;
        end
    end

    //------------------------------------------------------------------
    // Percentile scan and gain divide
    //------------------------------------------------------------------
    localparam int NW = DW + GF + 1;
    logic [NW-1:0] num, quo; logic [DW:0] rem, den;
    logic [$clog2(NW+1)-1:0] cnt;
    logic [31:0] cum, t_lo, t_hi;
    logic f_lo, f_hi, first_upd;
    logic [DW-1:0] m_lo, m_hi;           // measured
    logic [DW-1:0] lo_s, hi_s;           // smoothed / in use
    logic [GW-1:0] gain;

    function automatic logic [DW-1:0] iir(input logic [DW-1:0] c, t);
        logic signed [DW+1:0] d; d = $signed({2'b0,t}) - $signed({2'b0,c});
        return DW'($signed({2'b0,c}) + (d >>> IIR_SHIFT));
    endfunction

    // effective lo / hi with strength blend and minimum span
    logic [DW-1:0] e_lo, e_hi, n_lo, n_hi;
    logic [DW-1:0] pending_lo, solved_lo;
    always_comb begin
        logic [DW+5:0] a, b;
        logic [DW:0] mid;
        n_lo = first_upd ? m_lo : iir(lo_s, m_lo);
        n_hi = first_upd ? m_hi : iir(hi_s, m_hi);
        // strength: lo -> lo*k/16 , hi -> 255 - (255-hi)*k/16
        a = n_lo * cfg_strength;            e_lo = DW'(a >> 4);
        b = (MAXV - n_hi) * cfg_strength;   e_hi = DW'(MAXV - (b >> 4));
        mid = ({1'b0,e_lo} + {1'b0,e_hi}) >> 1;
        if ({1'b0,e_hi} < {1'b0,e_lo} + {1'b0,cfg_min_span}) begin
            e_lo = (mid > (cfg_min_span >> 1)) ? DW'(mid - (cfg_min_span >> 1)) : '0;
            e_hi = (e_lo + cfg_min_span > MAXV) ? DW'(MAXV) : DW'(e_lo + cfg_min_span);
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; idx <= '0; first_upd <= 1'b1;
            pending_lo <= '0; solved_lo <= '0;
            lo_s <= '0; hi_s <= DW'(MAXV); gain <= ONE; m_lo <= '0; m_hi <= DW'(MAXV);
            num <= '0; quo <= '0; rem <= '0; den <= '0; cnt <= '0; cum <= '0; t_lo <= '0; t_hi <= '0;
            f_lo <= 0; f_hi <= 0;
        end else case (st)
          S_IDLE: if (rotate) begin
                      t_lo <= (np >> LO_SHIFT) + 1;
                      t_hi <= np - (np >> HI_SHIFT);
                      cum <= '0; f_lo <= 0; f_hi <= 0; idx <= '0; st <= S_SCAN;
                  end
          S_SCAN: begin
                      logic [31:0] c2; c2 = cum + scan_bin; cum <= c2;
                      if (!f_lo && c2 >= t_lo) begin f_lo <= 1; m_lo <= idx[DW-1:0]; end
                      if (!f_hi && c2 >= t_hi) begin f_hi <= 1; m_hi <= idx[DW-1:0]; end
                      if (idx == MAXV) begin idx <= '0; st <= S_LOAD; end
                      else idx <= idx + 1'b1;
                  end
          S_LOAD: begin
                      lo_s <= n_lo; hi_s <= n_hi; pending_lo <= e_lo;
                      first_upd <= 1'b0;
                      num <= NW'(cfg_out_hi - cfg_out_lo) << GF;
                      den <= (e_hi > e_lo) ? (DW+1)'(e_hi - e_lo) : (DW+1)'(1);
                      rem <= '0; quo <= '0; cnt <= NW[$bits(cnt)-1:0]; st <= S_DIV;
                  end
          S_DIV: begin
                      logic [DW:0] r2; logic [NW-1:0] q2;
                      r2 = {rem[DW-1:0], num[NW-1]};
                      if (r2 >= den) begin rem <= r2 - den; q2 = {quo[NW-2:0],1'b1}; end
                      else           begin rem <= r2;       q2 = {quo[NW-2:0],1'b0}; end
                      num <= num << 1; quo <= q2; cnt <= cnt - 1'b1;
                      if (cnt == 1) begin
                          solved_lo <= pending_lo;
                          gain <= (q2 > cfg_gmax) ? cfg_gmax : GW'(q2);
                          st <= S_IDLE;
                      end
                 end
          default: st <= S_IDLE;
        endcase
    end
    assign sts_busy = (st != S_IDLE);
    assign sts_lo = m_lo; assign sts_hi = m_hi; assign sts_gain = gain;

    //------------------------------------------------------------------
    // Apply (latched at SOF)
    //------------------------------------------------------------------
    // manual gain = (out_hi-out_lo)/(hi-lo): manual values must be static
    // (small combinational divider, only evaluated as a constant in practice)
    logic [DW-1:0] sel_lo; logic [GW-1:0] sel_g;
    always_comb begin
        if (!cfg_enable)     begin sel_lo = '0;     sel_g = ONE; end
        else if (cfg_manual) begin sel_lo = cfg_lo;
            sel_g = (cfg_hi > cfg_lo) ? GW'((NW'(cfg_out_hi - cfg_out_lo) << GF) / (cfg_hi - cfg_lo)) : ONE; end
        else                 begin sel_lo = solved_lo; sel_g = gain; end
    end
    logic [DW-1:0] act_lo, act_olo;
    logic [GW-1:0] act_g;
    wire [DW-1:0] sel_olo = cfg_enable ? cfg_out_lo : '0;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin act_lo <= '0; act_olo <= '0; act_g <= ONE; end
        else if (s_valid && s_sof) begin act_lo <= sel_lo; act_olo <= sel_olo; act_g <= sel_g; end
    wire [DW-1:0] u_lo  = (s_valid && s_sof) ? sel_lo : act_lo;
    wire [GW-1:0] u_g   = (s_valid && s_sof) ? sel_g  : act_g;
    wire [DW-1:0] u_olo = sof ? sel_olo : act_olo;

    logic [DW-1:0] d1r, d1g, d1b, olo1, olo2;
    logic [DW+GW-1:0] p2r, p2g, p2b;
    function automatic logic [DW-1:0] subz(input logic [DW-1:0] a, b); return (a > b) ? a - b : '0; endfunction
    function automatic logic [DW-1:0] fin(input logic [DW+GW-1:0] p, input logic [DW-1:0] o);
        logic [DW+GW:0] t; t = ((p + (1 << (GF-1))) >> GF) + o;
        return (t > MAXV) ? DW'(MAXV) : t[DW-1:0];
    endfunction
    logic [GW-1:0] g1;
    always_ff @(posedge clk) begin
        d1r <= subz(s_r, u_lo); d1g <= subz(s_g, u_lo); d1b <= subz(s_b, u_lo); g1 <= u_g; olo1 <= u_olo;
        p2r <= d1r * g1; p2g <= d1g * g1; p2b <= d1b * g1; olo2 <= olo1;
        m_r <= fin(p2r, olo2); m_g <= fin(p2g, olo2); m_b <= fin(p2b, olo2);
    end
    logic [2:0] v, sf, el;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin v <= '0; sf <= '0; el <= '0; end
        else begin v <= {v[1:0], s_valid}; sf <= {sf[1:0], s_valid & s_sof}; el <= {el[1:0], s_valid & s_eol}; end
    assign m_valid = v[2]; assign m_sof = sf[2]; assign m_eol = el[2];
endmodule
