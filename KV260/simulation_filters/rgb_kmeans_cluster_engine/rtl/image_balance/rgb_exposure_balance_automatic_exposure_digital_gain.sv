//=============================================================================
// rgb_exposure_balance_automatic_exposure_digital_gain.sv
// Automatic exposure (AE) with digital gain for streaming RGB888 video.
// Place after rgb_colour_correction_colour_matrix, before contrast/gamma.
//
// Frame N statistics (luma Y = (77R + 150G + 29B) >> 8):
//   * Metering : weighted mean of Y. Pixels inside the centre window
//                (middle half of width and height) count cfg_center_wt
//                times (1 = average metering, 2..4 = centre weighted).
//   * Highlight: 256-bin luma histogram -> HL percentile (top 1/2^HL_SHIFT
//                of pixels, default ~1 %), found by scanning from bin 255.
// At the following SOF, freeze the completed frame for the gain solver:
//   g_mean = cfg_target * Nw / sumYw          (brings mean to target)
//   g_hl   = cfg_hl_target / Y_hl            (keeps highlights unclipped)
//   g      = min(g_mean, g_hl) when cfg_hl_protect, clamp [cfg_gmin, cfg_gmax]
//   Dead-band: if |g - gain| < gain >> DEADBAND_SHIFT, keep old gain
//   (prevents hunting / pumping). Else IIR: gain += (g - gain) >> IIR_SHIFT
//   (first frame applied directly).
// First SOF after the solver finishes (normally N+2): same gain on R, G, B (hue preserved) with saturation:
//   out = sat( (in * gain + 0.5) >> GF ). Optional highlight roll-off
//   (cfg_softclip): values above KNEE are compressed instead of hard clip.
// Gains are Q4.12, latched at SOF. sts_gain can drive sensor exposure in
// software (move gain into sensor shutter/analog gain, keep digital ~1.0).
// The live stream continues during the histogram scan and division.
//=============================================================================
module rgb_exposure_balance_automatic_exposure_digital_gain #(
    parameter int DW             = 8,
    parameter int GF             = 12,
    parameter int GW             = 16,
    parameter int XW             = 13,
    parameter int YW             = 13,
    parameter int CW             = 24,       // histogram bin width
    parameter int HL_SHIFT       = 7,        // highlight percentile = 1/128 (~0.8 %)
    parameter int IIR_SHIFT      = 2,
    parameter int DEADBAND_SHIFT = 5,        // 1/32 = ~3 %
    parameter int KNEE           = 224       // soft-clip knee
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,        // 0 = unity gain
    input  logic          cfg_manual,        // 1 = use cfg_gain
    input  logic [GW-1:0] cfg_gain,          // manual gain Q4.12
    input  logic [DW-1:0] cfg_target,        // target mean luma, e.g. 110
    input  logic [DW-1:0] cfg_hl_target,     // highlight luma target, e.g. 235
    input  logic          cfg_hl_protect,
    input  logic          cfg_softclip,
    input  logic [2:0]    cfg_center_wt,     // 1..4
    input  logic [GW-1:0] cfg_gmin,          // e.g. 0x0800 = 0.5
    input  logic [GW-1:0] cfg_gmax,          // e.g. 0x4000 = 4.0
    input  logic [XW-1:0] cfg_width,
    input  logic [YW-1:0] cfg_height,
    // status
    output logic [GW-1:0] sts_gain,
    output logic [DW-1:0] sts_mean_y,        // measured mean luma (last frame)
    output logic [DW-1:0] sts_hl_y,          // measured highlight luma
    output logic          sts_busy,
    // video in
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    // video out
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b
);
    localparam int NB = 1 << DW, MAXV = NB - 1;
    localparam logic [GW-1:0] ONE = GW'(1) << GF;
    localparam int SUMW = 40;

    //------------------------------------------------------------------
    // Luma + position
    //------------------------------------------------------------------
    logic [DW-1:0] y;
    logic [DW+8:0] yacc;
    assign yacc = 77*s_r + 150*s_g + 29*s_b;
    assign y    = yacc[DW+7:8];

    logic [XW-1:0] col; logic [YW-1:0] row;
    wire [XW-1:0] pcol = s_sof ? '0 : col;
    wire [YW-1:0] prow = s_sof ? '0 : row;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin col <= '0; row <= '0; end
        else if (s_valid) begin
            if (s_eol) begin col <= '0; row <= prow + 1'b1; end
            else begin col <= pcol + 1'b1; row <= prow; end
        end
    wire in_ctr = (pcol >= (cfg_width >> 2)) && (pcol < cfg_width - (cfg_width >> 2)) &&
                  (prow >= (cfg_height >> 2)) && (prow < cfg_height - (cfg_height >> 2));
    wire [2:0] wt = (in_ctr && cfg_center_wt > 1) ? ((cfg_center_wt > 4) ? 3'd4 : cfg_center_wt) : 3'd1;

    //------------------------------------------------------------------
    // Statistics
    //------------------------------------------------------------------
    typedef enum logic [2:0] {S_IDLE, S_SCAN, S_LOAD, S_DIV1, S_DIV2, S_DIV3, S_UPD} st_t;
    st_t st;
    logic [DW:0] idx;
    logic [CW-1:0] hist [2][NB];
    logic [NB-1:0] present [2];
    logic [SUMW-1:0] sumY, sumY_s;
    logic [31:0] nW, nW_s, nP;
    logic frame_seen, active;
    wire sof = s_valid && s_sof;
    wire rotate = sof && frame_seen && st == S_IDLE;
    wire write_bank = active ^ rotate;
    wire [CW-1:0] scan_bin = present[!active][idx[DW-1:0]]
                             ? hist[!active][idx[DW-1:0]] : '0;

    // While the solver consumes one bank the live stream fills the other.
    // At SOF a bitmap logically clears the entire new histogram. If a tiny
    // frame ends before the solver is idle, keep its pending snapshot intact.
    always_ff @(posedge clk) begin
        if (s_valid)
            hist[write_bank][y] <= sof || !present[write_bank][y]
                                   ? CW'(1) : hist[write_bank][y] + 1'b1;
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sumY <= '0; nW <= '0; nP <= '0; frame_seen <= 0; active <= 0;
            sumY_s <= '0; nW_s <= '0; present[0] <= '0; present[1] <= '0;
        end else if (sof) begin
            present[write_bank] <= NB'(1) << y;
            frame_seen <= 1; active <= write_bank;
            if (rotate) begin sumY_s <= sumY; nW_s <= nW; end
            sumY <= y * wt; nW <= wt; nP <= 32'd1;
        end else if (s_valid) begin
            present[write_bank][y] <= 1;
            sumY <= sumY + y * wt; nW <= nW + wt; nP <= nP + 1'b1;
        end
    end

    //------------------------------------------------------------------
    // Solver
    //------------------------------------------------------------------
    localparam int NW = SUMW + DW + GF + 2;
    logic [NW-1:0] num, quo; logic [SUMW:0] rem; logic [SUMW-1:0] den;
    logic [$clog2(NW+1)-1:0] cnt;
    logic [31:0] cum, tgt;
    logic [DW-1:0] hl, mean_y;
    logic hl_found;
    logic [NW-1:0] g_mean, g_hl;
    logic [GW-1:0] gain;
    logic first_upd;

    function automatic logic [GW-1:0] clampg(input logic [NW-1:0] q);
        if (q < cfg_gmin) return cfg_gmin; else if (q > cfg_gmax) return cfg_gmax; else return q[GW-1:0];
    endfunction

    task automatic div_step(output logic done, output logic [NW-1:0] qout);
        logic [SUMW:0] r2; logic [NW-1:0] q2;
        r2 = {rem[SUMW-1:0], num[NW-1]};
        if (r2 >= {1'b0,den}) begin rem <= r2 - {1'b0,den}; q2 = {quo[NW-2:0],1'b1}; end
        else                  begin rem <= r2;              q2 = {quo[NW-2:0],1'b0}; end
        num <= num << 1; quo <= q2; cnt <= cnt - 1'b1;
        done = (cnt == 1); qout = q2;
    endtask

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; idx <= '0; first_upd <= 1'b1; gain <= ONE;
            num <= '0; quo <= '0; rem <= '0; den <= '0; cnt <= '0; cum <= '0; tgt <= '0;
            hl <= '0; hl_found <= 0; g_mean <= '0; g_hl <= '0; mean_y <= '0;
        end else case (st)
          S_IDLE: if (rotate) begin
                      tgt <= (nP >> HL_SHIFT) + 1; cum <= '0; hl_found <= 1'b0; hl <= '0;
                      idx <= (DW+1)'(MAXV); st <= S_SCAN;
                  end
          S_SCAN: begin                               // from bin 255 downwards
                      if (!hl_found) begin
                          cum <= cum + scan_bin;
                          if (cum + scan_bin >= tgt) begin hl_found <= 1'b1; hl <= idx[DW-1:0]; end
                      end
                      if (idx == 0) begin idx <= '0; st <= S_LOAD; end
                      else idx <= idx - 1'b1;
                  end
          S_LOAD: begin
                      num <= NW'(cfg_target) * NW'(nW_s) << GF;
                      den <= (sumY_s == 0) ? SUMW'(1) : sumY_s;
                      rem <= '0; quo <= '0; cnt <= NW[$bits(cnt)-1:0]; st <= S_DIV1;
                  end
          S_DIV1: begin logic d; logic [NW-1:0] q; div_step(d, q);
                      if (d) begin
                          g_mean <= q;
                          num <= NW'(cfg_hl_target) << GF;
                          den <= (hl == 0) ? SUMW'(1) : SUMW'(hl);
                          rem <= '0; quo <= '0; cnt <= NW[$bits(cnt)-1:0]; st <= S_DIV2;
                      end
                  end
          S_DIV2: begin logic d; logic [NW-1:0] q; div_step(d, q);
                      if (d) begin                       // status: mean = sumY / nW
                          g_hl <= q; num <= NW'(sumY_s); den <= (nW_s == 0) ? SUMW'(1) : SUMW'(nW_s);
                          rem <= '0; quo <= '0; cnt <= NW[$bits(cnt)-1:0]; st <= S_DIV3;
                      end
                  end
          S_DIV3: begin logic d; logic [NW-1:0] q; div_step(d, q);
                      if (d) begin mean_y <= (q > MAXV) ? DW'(MAXV) : q[DW-1:0]; st <= S_UPD; end
                  end
          S_UPD: begin
                      logic [GW-1:0] g, diff; logic signed [GW:0] dd;
                      g = clampg((cfg_hl_protect && g_hl < g_mean) ? g_hl : g_mean);
                      diff = (g > gain) ? g - gain : gain - g;
                      dd = $signed({1'b0,g}) - $signed({1'b0,gain});
                      if (first_upd) gain <= g;
                      else if (diff >= (gain >> DEADBAND_SHIFT)) gain <= GW'($signed({1'b0,gain}) + (dd >>> IIR_SHIFT));
                      first_upd <= 1'b0;
                      st <= S_IDLE;
                  end
          default: st <= S_IDLE;
        endcase
    end
    assign sts_busy = (st != S_IDLE);
    assign sts_gain = gain;
    assign sts_hl_y = hl;
    assign sts_mean_y = mean_y;

    //------------------------------------------------------------------
    // Apply gain (latched at SOF), optional soft clip
    //------------------------------------------------------------------
    wire [GW-1:0] sel_g = !cfg_enable ? ONE : cfg_manual ? cfg_gain : gain;
    logic [GW-1:0] act_g;
    logic act_soft, soft_stage1;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin act_g <= ONE; act_soft <= 0; end
        else if (sof) begin act_g <= sel_g; act_soft <= cfg_enable && cfg_softclip; end
    wire [GW-1:0] use_g = (s_valid && s_sof) ? sel_g : act_g;

    function automatic logic [DW-1:0] shape(input logic [DW+GW-1:0] p, input logic soften);
        logic [DW+GW-1:0] t; t = (p + (1 << (GF-1))) >> GF;
        if (!soften) return (t > MAXV) ? DW'(MAXV) : t[DW-1:0];
        // soft clip: above KNEE, compress 4:1 until 255
        if (t <= KNEE) return t[DW-1:0];
        t = KNEE + ((t - KNEE) >> 2);
        return (t > MAXV) ? DW'(MAXV) : t[DW-1:0];
    endfunction

    logic [DW+GW-1:0] pr, pg, pb;
    logic v1, sf1, el1;
    always_ff @(posedge clk) begin
        soft_stage1 <= sof ? cfg_enable && cfg_softclip : act_soft;
        pr <= s_r * use_g; pg <= s_g * use_g; pb <= s_b * use_g;
        m_r <= shape(pr, soft_stage1); m_g <= shape(pg, soft_stage1); m_b <= shape(pb, soft_stage1);
    end
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) {v1,sf1,el1,m_valid,m_sof,m_eol} <= '0;
        else begin
            {v1,sf1,el1} <= {s_valid, s_valid & s_sof, s_valid & s_eol};
            {m_valid,m_sof,m_eol} <= {v1,sf1,el1};
        end
endmodule
