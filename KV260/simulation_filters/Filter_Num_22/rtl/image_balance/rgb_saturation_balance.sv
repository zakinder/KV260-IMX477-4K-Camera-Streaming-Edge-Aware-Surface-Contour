//=============================================================================
// rgb_saturation_balance.sv
// Automatic saturation balance + vibrance for streaming RGB888 video.
// Place after rgb_local_contrast, before edge-preserving smoothing /
// k-means clustering.
//
// Per pixel (Y = (77R + 150G + 29B) >> 8, sat = max(R,G,B) - min(R,G,B)):
//     out_c = Y + ((c - Y) * k) >> 12          (c = R, G, B; hue kept)
//   k (Q4.12) is built from:
//     1. global gain G : auto (frame statistics) or manual
//     2. vibrance      : k = G + cfg_vibrance*(255 - sat) >> 4
//                        -> dull colours are boosted more than vivid ones
//     3. dark roll-off : for Y < 2^cfg_dark_shift the boost fades to 1.0,
//                        so noise in black areas does not become colour
//     4. skin protect  : for skin-like pixels (R > G > B, moderate sat)
//                        the boost is scaled by cfg_skin_keep/16
//     5. clamp to [0, cfg_kmax]
//
// Auto mode (frame N statistics normally take effect at SOF N+2):
//     mean_sat = sum(sat) / N over pixels with Y in [16, 239]
//     G = cfg_target_sat / mean_sat, clamped to [cfg_gmin, cfg_gmax],
//     IIR smoothed (first frame direct), latched at SOF.
// Latency: 4 clocks. The solver runs while accepting subsequent pixels.
//=============================================================================
module rgb_saturation_balance #(
    parameter int DW        = 8,
    parameter int GF        = 12,
    parameter int GW        = 16,
    parameter int SUMW      = 40,
    parameter int IIR_SHIFT = 2,
    parameter bit SHADOW_CHROMA = 0
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,
    input  logic          cfg_manual,        // 1 = cfg_gain is G
    input  logic [GW-1:0] cfg_gain,          // Q4.12
    input  logic [DW-1:0] cfg_target_sat,    // e.g. 45
    input  logic [GW-1:0] cfg_gmin,          // e.g. 0x0C00 = 0.75
    input  logic [GW-1:0] cfg_gmax,          // e.g. 0x1800 = 1.5
    input  logic [GW-1:0] cfg_kmax,          // e.g. 0x2000 = 2.0
    input  logic [7:0]    cfg_vibrance,      // e.g. 32 (0 = off)
    input  logic [3:0]    cfg_dark_shift,    // e.g. 6 -> fade below Y=64
    input  logic          cfg_skin_protect,
    input  logic [4:0]    cfg_skin_keep,     // 0..16, e.g. 8 = half boost
    // status
    output logic [GW-1:0] sts_gain,
    output logic [DW-1:0] sts_mean_sat,
    output logic          sts_busy,
    // video
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b
);
    localparam int MAXV = (1 << DW) - 1;
    localparam logic [GW-1:0] ONE = GW'(1) << GF;

    //------------------------------------------------------------------
    // Stage 0 (comb): luma, max, min, sat
    //------------------------------------------------------------------
    logic [DW+8:0] yacc; logic [DW-1:0] y0, mx0, mn0, sat0;
    always_comb begin
        yacc = 77*s_r + 150*s_g + 29*s_b; y0 = yacc[DW+7:8];
        mx0 = (s_r > s_g) ? s_r : s_g; mx0 = (mx0 > s_b) ? mx0 : s_b;
        mn0 = (s_r < s_g) ? s_r : s_g; mn0 = (mn0 < s_b) ? mn0 : s_b;
        sat0 = mx0 - mn0;
    end

    //------------------------------------------------------------------
    // Statistics + gain solver
    //------------------------------------------------------------------
    logic [SUMW-1:0] ssum, ssum_s; logic [31:0] scnt, scnt_s;
    logic frame_seen, start;
    wire  use_px = (y0 >= 16) && (y0 <= 239);
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin ssum <= '0; scnt <= '0; ssum_s <= '0; scnt_s <= '0; frame_seen <= 0; start <= 0; end
        else begin
            start <= 1'b0;
            if (s_valid && s_sof) begin
                start <= frame_seen; frame_seen <= 1'b1;
                ssum_s <= ssum; scnt_s <= scnt;
                ssum <= use_px ? sat0 : '0; scnt <= use_px;
            end else if (s_valid && use_px) begin ssum <= ssum + sat0; scnt <= scnt + 1'b1; end
        end

    // two sequential divisions: mean_sat = ssum/scnt ; G = target<<GF / mean_sat
    localparam int NW = SUMW + GF;
    typedef enum logic [1:0] {S_IDLE, S_D1, S_D2, S_UPD} st_t;
    st_t st;
    logic [NW-1:0] num, quo; logic [SUMW:0] rem; logic [SUMW-1:0] den;
    logic [$clog2(NW+1)-1:0] cnt; logic [DW-1:0] msat; logic [NW-1:0] gq; logic [GW-1:0] gain; logic first;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; num <= '0; quo <= '0; rem <= '0; den <= '0; cnt <= '0;
            msat <= '0; gq <= '0; gain <= ONE; first <= 1'b1;
        end else begin
            logic [SUMW:0] r2; logic [NW-1:0] q2;
            r2 = {rem[SUMW-1:0], num[NW-1]};
            q2 = (r2 >= {1'b0,den}) ? {quo[NW-2:0],1'b1} : {quo[NW-2:0],1'b0};
            case (st)
              S_IDLE: if (start) begin
                          num <= NW'(ssum_s); den <= (scnt_s == 0) ? SUMW'(1) : SUMW'(scnt_s);
                          rem <= '0; quo <= '0; cnt <= $bits(cnt)'(NW); st <= S_D1;
                      end
              S_D1, S_D2: begin
                          rem <= (r2 >= {1'b0,den}) ? r2 - {1'b0,den} : r2;
                          num <= num << 1; quo <= q2; cnt <= cnt - 1'b1;
                          if (cnt == 1) begin
                              if (st == S_D1) begin
                                  msat <= (q2 > MAXV) ? DW'(MAXV) : q2[DW-1:0];
                                  num <= NW'(cfg_target_sat) << GF;
                                  den <= (q2 == 0) ? SUMW'(1) : SUMW'(q2);
                                  rem <= '0; quo <= '0; cnt <= $bits(cnt)'(NW); st <= S_D2;
                              end else begin gq <= q2; st <= S_UPD; end
                          end
                      end
              S_UPD: begin
                          logic [GW-1:0] g; logic signed [GW:0] d;
                          g = (gq < cfg_gmin) ? cfg_gmin : (gq > cfg_gmax) ? cfg_gmax : gq[GW-1:0];
                          d = $signed({1'b0,g}) - $signed({1'b0,gain});
                          gain <= first ? g : GW'($signed({1'b0,gain}) + (d >>> IIR_SHIFT));
                          first <= 1'b0; st <= S_IDLE;
                      end
            endcase
        end
    end
    assign sts_busy = (st != S_IDLE); assign sts_gain = gain; assign sts_mean_sat = msat;

    // global gain latched at SOF
    wire  [GW-1:0] gsel = cfg_manual ? cfg_gain : gain;
    logic [GW-1:0] gact;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) gact <= ONE; else if (s_valid && s_sof) gact <= gsel;
    wire  [GW-1:0] G = (s_valid && s_sof) ? gsel : gact;

    //------------------------------------------------------------------
    // Stage 1: vibrance + skin detect
    //------------------------------------------------------------------
    logic [DW-1:0] r1, g1, b1, y1; logic [GW+1:0] k1; logic skin1;
    // RGB888 profile. Q6 retains 1/4 chroma in near-neutral shadows.
    // Either increasing luma or increasing colour span restores full gain.
    logic [6:0] keep1;
    always_ff @(posedge clk) begin
        int unsigned by_luma, by_span, keep;
        by_luma = y0 > 64 ? 16 + (int'(unsigned'(y0)) - 64) : 16;
        by_span = sat0 > 16 ? 16 + 2 * (int'(unsigned'(sat0)) - 16) : 16;
        keep = by_luma > by_span ? by_luma : by_span;
        keep1 <= keep > 64 ? 7'd64 : keep[6:0];
        k1 <= G + ((cfg_vibrance * (MAXV - sat0)) >> 4);
        // skin: R > G > B, sat 20..140, R-G >= sat/4 (warm hue band)
        skin1 <= (s_r > s_g) && (s_g > s_b) && (sat0 >= 20) && (sat0 <= 140) && ((s_r - s_g) >= (sat0 >> 2));
        r1 <= s_r; g1 <= s_g; b1 <= s_b; y1 <= y0;
    end
    //------------------------------------------------------------------
    // Stage 2: skin protect, dark roll-off, clamp
    //------------------------------------------------------------------
    logic [DW-1:0] r2, g2, b2, y2; logic [GW-1:0] k2;
    always_ff @(posedge clk) begin
        logic signed [GW+DW+3:0] e; logic [GW+1:0] k;
        e = $signed({2'b0,k1}) - $signed({2'b0,ONE});                     // boost above 1.0
        if (cfg_skin_protect && skin1) e = (e * $signed({1'b0,cfg_skin_keep})) >>> 4;
        if (y1 < (1 << cfg_dark_shift)) e = (e * $signed({1'b0,y1})) >>> cfg_dark_shift;
        e = e + $signed({2'b0,ONE});
        if (e < 0) k = '0; else k = e[GW+1:0];
        if (k > cfg_kmax) k = cfg_kmax;
        if (SHADOW_CHROMA)
            k2 <= ((k * keep1) + 32'd32) >> 6;
        else
            k2 <= k[GW-1:0];
        r2 <= r1; g2 <= g1; b2 <= b1; y2 <= y1;
    end
    //------------------------------------------------------------------
    // Stage 3: chroma scale; Stage 4: saturate
    //------------------------------------------------------------------
    logic signed [DW+GW+1:0] dr, dg, db; logic [DW-1:0] y3, r3, g3, b3;
    always_ff @(posedge clk) begin
        dr <= ($signed({1'b0,r2}) - $signed({1'b0,y2})) * $signed({1'b0,k2});
        dg <= ($signed({1'b0,g2}) - $signed({1'b0,y2})) * $signed({1'b0,k2});
        db <= ($signed({1'b0,b2}) - $signed({1'b0,y2})) * $signed({1'b0,k2});
        y3 <= y2; r3 <= r2; g3 <= g2; b3 <= b2;
    end
    function automatic logic [DW-1:0] fin(input logic [DW-1:0] yy, input logic signed [DW+GW+1:0] d);
        logic signed [DW+GW+2:0] t; t = $signed({1'b0,yy}) + ((d + (1 << (GF-1))) >>> GF);
        return (t < 0) ? '0 : (t > MAXV) ? DW'(MAXV) : t[DW-1:0];
    endfunction
    logic [3:0] v, sf, el, en;
    always_ff @(posedge clk) begin
        m_r <= en[2] ? fin(y3, dr) : r3;
        m_g <= en[2] ? fin(y3, dg) : g3;
        m_b <= en[2] ? fin(y3, db) : b3;
    end
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin v <= '0; sf <= '0; el <= '0; en <= '0; end
        else begin
            v <= {v[2:0], s_valid}; sf <= {sf[2:0], s_valid & s_sof};
            el <= {el[2:0], s_valid & s_eol}; en <= {en[2:0], cfg_enable};
        end
    assign m_valid = v[3]; assign m_sof = sf[3]; assign m_eol = el[3];
endmodule
