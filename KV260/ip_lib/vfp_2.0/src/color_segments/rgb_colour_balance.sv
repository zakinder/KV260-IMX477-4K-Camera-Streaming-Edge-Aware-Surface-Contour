//=============================================================================
// rgb_colour_balance.sv
// Automatic white / colour balance for a streaming RGB888 video pipeline.
// Place BEFORE rgb_kmeans_cluster_engine.
//
// Algorithm (robust, frame based):
//   1. Statistics on frame N (gray-pixel + gray-world hybrid)
//      - Reject dark pixels      : max(R,G,B) <  DARK_TH   (noise dominated)
//      - Reject clipped pixels   : max(R,G,B) >= CLIP_TH   (colour lost)
//      - "Near-gray" pixels      : max-min <= (max >> GRAY_SHIFT)
//        Their R,G,B sums are accumulated separately (best estimate of the
//        illuminant). All valid pixels are also accumulated (gray-world).
//   2. At the next accepted SOF: if enough gray pixels (>= MIN_GRAY_PCT of
//      valid pixels) use gray-pixel sums, else gray-world sums.
//        gain_R = sumG / sumR , gain_B = sumG / sumB , gain_G = 1.0
//      Gains are Q4.12, clamped to [GAIN_MIN, GAIN_MAX], then smoothed
//      with an IIR (gain += (new-gain) >> IIR_SHIFT) to avoid flicker.
//   3. Frame N+2 pixels (solver completes during N+1): out = sat8((in * gain) >> 12). 2-cycle latency.
//
// Interface: AXI4-Stream style video (tuser = SOF, tlast = EOL).
// Register override: when cfg_manual=1, cfg_gain_* are used directly.
//=============================================================================
module rgb_colour_balance #(
    parameter int DW          = 8,
    parameter int GF          = 12,              // gain fractional bits
    parameter int GW          = 16,              // gain width (Q4.12)
    parameter int SUMW        = 40,
    parameter int DARK_TH     = 16,
    parameter int CLIP_TH     = 250,
    parameter int GRAY_SHIFT  = 2,               // near-gray: spread <= 25% of max
    parameter int MIN_GRAY_PCT_SHIFT = 5,        // need >= 1/32 of valid pixels gray
    parameter int IIR_SHIFT   = 2,               // 0 = no smoothing
    parameter logic [GW-1:0] GAIN_MIN = 16'h0800, // 0.5
    parameter logic [GW-1:0] GAIN_MAX = 16'h4000  // 4.0
)(
    input  logic              clk,
    input  logic              rst_n,
    // config
    input  logic              cfg_enable,        // 0 = bypass
    input  logic              cfg_manual,
    input  logic [GW-1:0]     cfg_gain_r,
    input  logic [GW-1:0]     cfg_gain_g,
    input  logic [GW-1:0]     cfg_gain_b,
    // status
    output logic [GW-1:0]     sts_gain_r,
    output logic [GW-1:0]     sts_gain_g,
    output logic [GW-1:0]     sts_gain_b,
    output logic              sts_used_gray,     // 1 = gray-pixel estimate used
    // video in
    input  logic              s_valid,
    input  logic              s_sof,
    input  logic              s_eol,
    input  logic [DW-1:0]     s_r, s_g, s_b,
    // video out
    output logic              m_valid,
    output logic              m_sof,
    output logic              m_eol,
    output logic [DW-1:0]     m_r, m_g, m_b
);
    localparam logic [GW-1:0] ONE = GW'(1) << GF;

    //------------------------------------------------------------------
    // 1. Statistics
    //------------------------------------------------------------------
    logic [DW-1:0] mx, mn;
    always_comb begin
        mx = (s_r > s_g) ? s_r : s_g;  mx = (mx > s_b) ? mx : s_b;
        mn = (s_r < s_g) ? s_r : s_g;  mn = (mn < s_b) ? mn : s_b;
    end
    wire px_valid = (mx >= DARK_TH) && (mx < CLIP_TH);
    wire px_gray  = px_valid && ((mx - mn) <= (mx >> GRAY_SHIFT));

    logic [SUMW-1:0] aR, aG, aB, gR, gG, gB;   // all-valid / gray sums
    logic [31:0]     aN, gN;
    logic            frame_seen, frame_done;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            {aR,aG,aB,gR,gG,gB} <= '0; aN <= '0; gN <= '0;
            frame_seen <= 1'b0; frame_done <= 1'b0;
        end else begin
            frame_done <= 1'b0;
            if (s_valid) begin
                if (s_sof) begin
                    frame_done <= frame_seen;        // previous frame complete
                    frame_seen <= 1'b1;
                    // latch handled in solver; restart sums with this pixel
                    aR <= px_valid ? s_r : '0; aG <= px_valid ? s_g : '0;
                    aB <= px_valid ? s_b : '0; aN <= px_valid;
                    gR <= px_gray  ? s_r : '0; gG <= px_gray  ? s_g : '0;
                    gB <= px_gray  ? s_b : '0; gN <= px_gray;
                end else begin
                    if (px_valid) begin aR<=aR+s_r; aG<=aG+s_g; aB<=aB+s_b; aN<=aN+1; end
                    if (px_gray)  begin gR<=gR+s_r; gG<=gG+s_g; gB<=gB+s_b; gN<=gN+1; end
                end
            end
        end
    end

    // Snapshot of the finished frame (taken on SOF before sums restart)
    logic [SUMW-1:0] sR, sG, sB;
    logic            use_gray;
    always_ff @(posedge clk) begin
        if (s_valid && s_sof && frame_seen) begin
            use_gray <= (gN != 0) && (gN >= (aN >> MIN_GRAY_PCT_SHIFT));
            if ((gN != 0) && (gN >= (aN >> MIN_GRAY_PCT_SHIFT))) begin
                sR <= gR; sG <= gG; sB <= gB;
            end else begin
                sR <= aR; sG <= aG; sB <= aB;
            end
        end
    end

    //------------------------------------------------------------------
    // 2. Gain solver: sequential divider (SUMW+GF cycles per channel)
    //    q = (sG << GF) / sX   -- starts after the following SOF
    //------------------------------------------------------------------
    localparam int NW = SUMW + GF;
    typedef enum logic [2:0] {IDLE, DIV_R, DIV_B, UPDATE} st_t;
    st_t st;
    logic [NW-1:0]   num, quo;
    logic [SUMW:0]   rem;
    logic [SUMW-1:0] den;
    logic [$clog2(NW+1)-1:0] cnt;
    logic [NW-1:0]   qR, qB;
    logic [GW-1:0]   gain_r, gain_b;
    logic            used_gray_r;
    logic            first_upd;   // first estimate is applied directly (no IIR)

    function automatic logic [GW-1:0] clampg(input logic [NW-1:0] q);
        if (q < GAIN_MIN)       return GAIN_MIN;
        else if (q > GAIN_MAX)  return GAIN_MAX;
        else                    return q[GW-1:0];
    endfunction

    function automatic logic [GW-1:0] iir(input logic [GW-1:0] cur, input logic [GW-1:0] tgt);
        logic signed [GW:0] d;
        d = $signed({1'b0,tgt}) - $signed({1'b0,cur});
        return GW'($signed({1'b0,cur}) + (d >>> IIR_SHIFT));
    endfunction

    logic start_d;
    always_ff @(posedge clk) start_d <= frame_done;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= IDLE; gain_r <= ONE; gain_b <= ONE; used_gray_r <= 1'b0; first_upd <= 1'b1;
            cnt <= '0; num <= '0; quo <= '0; rem <= '0; den <= '0; qR <= '0; qB <= '0;
        end else begin
            case (st)
            IDLE: if (start_d) begin
                      if (sR == 0 || sB == 0 || sG == 0) begin
                          qR <= NW'(ONE); qB <= NW'(ONE); st <= UPDATE;   // no data: unity
                      end else begin
                          num <= NW'(sG) << GF; den <= sR; rem <= '0; quo <= '0;
                          cnt <= NW[$bits(cnt)-1:0]; st <= DIV_R;
                      end
                  end
            DIV_R, DIV_B: begin
                logic [SUMW:0] r2;
                r2 = {rem[SUMW-1:0], num[NW-1]};
                num <= num << 1;
                if (r2 >= {1'b0,den}) begin rem <= r2 - {1'b0,den}; quo <= {quo[NW-2:0],1'b1}; end
                else                  begin rem <= r2;              quo <= {quo[NW-2:0],1'b0}; end
                cnt <= cnt - 1'b1;
                if (cnt == 1) begin
                    if (st == DIV_R) begin
                        qR  <= (r2 >= {1'b0,den}) ? {quo[NW-2:0],1'b1} : {quo[NW-2:0],1'b0};
                        num <= NW'(sG) << GF; den <= sB; rem <= '0; quo <= '0;
                        cnt <= NW[$bits(cnt)-1:0]; st <= DIV_B;
                    end else begin
                        qB  <= (r2 >= {1'b0,den}) ? {quo[NW-2:0],1'b1} : {quo[NW-2:0],1'b0};
                        st  <= UPDATE;
                    end
                end
            end
            UPDATE: begin
                gain_r <= first_upd ? clampg(qR) : iir(gain_r, clampg(qR));
                gain_b <= first_upd ? clampg(qB) : iir(gain_b, clampg(qB));
                first_upd <= 1'b0;
                used_gray_r <= use_gray;
                st <= IDLE;
            end
            default: st <= IDLE;
            endcase
        end
    end

    //------------------------------------------------------------------
    // 3. Apply gains (gains latched at SOF so a frame never changes mid-way)
    //------------------------------------------------------------------
    logic [GW-1:0] ar, ag, ab;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin ar <= ONE; ag <= ONE; ab <= ONE; end
        else if (s_valid && s_sof) begin
            if (!cfg_enable)     begin ar <= ONE;        ag <= ONE;        ab <= ONE;        end
            else if (cfg_manual) begin ar <= cfg_gain_r; ag <= cfg_gain_g; ab <= cfg_gain_b; end
            else                 begin ar <= gain_r;     ag <= ONE;        ab <= gain_b;     end
        end
    end
    // gains to use for the SOF pixel itself (same-cycle selection)
    wire [GW-1:0] ur = (s_sof) ? (!cfg_enable ? ONE : cfg_manual ? cfg_gain_r : gain_r) : ar;
    wire [GW-1:0] ug = (s_sof) ? (!cfg_enable ? ONE : cfg_manual ? cfg_gain_g : ONE)    : ag;
    wire [GW-1:0] ub = (s_sof) ? (!cfg_enable ? ONE : cfg_manual ? cfg_gain_b : gain_b) : ab;

    logic [DW+GW-1:0] pr, pg, pb;
    logic v1, sof1, eol1;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin v1<=0; sof1<=0; eol1<=0; m_valid<=0; m_sof<=0; m_eol<=0; end
        else begin
            v1 <= s_valid; sof1 <= s_valid & s_sof; eol1 <= s_valid & s_eol;
            m_valid <= v1; m_sof <= sof1; m_eol <= eol1;
        end
    end
    always_ff @(posedge clk) begin
        pr <= s_r * ur;  pg <= s_g * ug;  pb <= s_b * ub;            // stage 1: multiply
        m_r <= sat(pr);  m_g <= sat(pg);  m_b <= sat(pb);            // stage 2: round+saturate
    end
    function automatic logic [DW-1:0] sat(input logic [DW+GW-1:0] p);
        logic [DW+GW-1:0] t;
        t = (p + (1 << (GF-1))) >> GF;
        return (t > {DW{1'b1}}) ? {DW{1'b1}} : t[DW-1:0];
    endfunction

    assign sts_gain_r = gain_r;
    assign sts_gain_g = ONE;
    assign sts_gain_b = gain_b;
    assign sts_used_gray = used_gray_r;
endmodule
