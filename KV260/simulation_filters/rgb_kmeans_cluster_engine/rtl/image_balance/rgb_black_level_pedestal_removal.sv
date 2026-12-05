//=============================================================================
// rgb_black_level_pedestal_removal.sv
// Automatic black level / pedestal removal for streaming RGB888 video.
// Place FIRST in the pre-clustering chain (before rgb_colour_balance).
//
// Algorithm (frame based, robust):
//   1. Frame N: per-channel 256-bin histograms (R, G, B).
//   2. At the next SOF: scan bins 0..BL_MAX, accumulate counts; the black
//      level of a channel is the first bin where the cumulative count
//      reaches  total_valid_pixels >> PCT_SHIFT  (default ~0.1 % percentile).
//      Using a low percentile (not the minimum) ignores dead / noisy pixels.
//      cfg_link = 1 : use the minimum of the three levels for all channels
//                     (removes pedestal only, keeps shadow colour)
//      cfg_link = 0 : independent per-channel levels (also removes a
//                     colour-tinted pedestal / flare in the shadows)
//      Levels are clamped to BL_MAX and IIR-smoothed (first frame direct).
//   3. Rescale gain per channel so white stays white:
//        gain = (MAXV << GF) / (MAXV - bl)      (sequential divider)
//   4. First SOF after the solver finishes (normally frame N+2):  out = sat( ((in - bl) clamp>=0) * gain >> GF ).
//      Latency 2 clocks. Levels/gains are latched at SOF only.
//
// Interface identical to rgb_colour_balance (valid / sof / eol / r,g,b).
//=============================================================================
module rgb_black_level_pedestal_removal #(
    parameter int DW         = 8,
    parameter int GF         = 12,
    parameter int GW         = 16,
    parameter int CW         = 24,     // histogram bin width (4K frame = 8.3M px)
    parameter int BL_MAX     = 64,     // never remove more than this
    parameter int PCT_SHIFT  = 10,     // percentile = 1/1024 of pixels
    parameter int IIR_SHIFT  = 2,
    parameter bit RESCALE    = 1       // 1 = stretch back to full range
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,
    input  logic          cfg_manual,     // 1 = use cfg_bl_*
    input  logic          cfg_link,       // 1 = same level on all channels
    input  logic [DW-1:0] cfg_bl_r, cfg_bl_g, cfg_bl_b,
    // status
    output logic [DW-1:0] sts_bl_r, sts_bl_g, sts_bl_b,
    output logic          sts_busy,       // statistics scan running
    // video in
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    // video out
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b
);
    localparam int  NB   = 1 << DW;
    localparam int  MAXV = NB - 1;
    localparam logic [GW-1:0] ONE = GW'(1) << GF;

    //------------------------------------------------------------------
    // Keep a completed frame immutable while collecting the next one.
    // Only dark bins through BL_MAX can affect this percentile. A bitmap
    // invalidates old entries in one clock, including at back-to-back SOFs.
    localparam int BINS = BL_MAX + 1;
    logic [CW-1:0] hist [3][2][BINS];
    logic [BINS-1:0] present [3][2];
    logic [31:0] npix;
    logic frame_seen, active;
    typedef enum logic [2:0] {S_IDLE, S_SCAN, S_LEVEL, S_DIV, S_UPD} st_t;
    st_t st;
    logic [DW:0] idx;
    wire sof = s_valid && s_sof;
    wire rotate = sof && frame_seen && st == S_IDLE;
    wire write_bank = active ^ rotate;
    wire [DW-1:0] pixel [3];
    assign pixel = '{s_r, s_g, s_b};
    wire [CW-1:0] scan_bin [3];

    for (genvar c=0; c<3; c++) begin : g_hist
        wire [DW-1:0] value = pixel[c];
        wire dark = value <= BL_MAX;
        assign scan_bin[c] = present[c][!active][idx] ? hist[c][!active][idx] : '0;
        always_ff @(posedge clk) begin
            if (s_valid && dark)
                hist[c][write_bank][value] <= sof || !present[c][write_bank][value]
                                              ? CW'(1) : hist[c][write_bank][value] + 1'b1;
        end
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                present[c][0] <= '0;
                present[c][1] <= '0;
            end else if (sof) begin
                present[c][write_bank] <= dark ? (BINS'(1) << value) : '0;
            end else if (s_valid && dark)
                present[c][write_bank][value] <= 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin npix <= 0; frame_seen <= 0; active <= 0; end
        else if (sof) begin
            npix <= 1; frame_seen <= 1; active <= write_bank;
        end else if (s_valid) npix <= npix + 1'b1;
    end

    //------------------------------------------------------------------
    // 2. Percentile scan, clear, gain division
    //------------------------------------------------------------------
    logic [31:0]   cr, cg, cb, target;
    logic [DW-1:0] lr, lg, lb;            // measured levels
    logic          fr, fg, fb;            // found flags
    logic [DW-1:0] bl_r, bl_g, bl_b;      // smoothed levels in use
    logic [GW-1:0] gn_r, gn_g, gn_b;      // rescale gains
    logic          first_upd;
    logic [DW-1:0] next_r, next_g, next_b;
    logic [GW-1:0] next_gr, next_gg;

    // sequential divider: (MAXV<<GF) / (MAXV-bl), 3 channels in turn
    localparam int NW = DW + GF + 1;
    logic [NW-1:0] num, quo;  logic [DW:0] rem, den;
    logic [$clog2(NW+1)-1:0] cnt;  logic [1:0] ch;

    function automatic logic [DW-1:0] iir(input logic [DW-1:0] c, input logic [DW-1:0] t);
        logic signed [DW+1:0] d; d = $signed({2'b0,t}) - $signed({2'b0,c});
        return DW'($signed({2'b0,c}) + (d >>> IIR_SHIFT));
    endfunction
    function automatic logic [DW-1:0] mn3(input logic [DW-1:0] a,b,c);
        logic [DW-1:0] m; m = (a<b)?a:b; return (m<c)?m:c;
    endfunction

    logic [DW-1:0] nl_r, nl_g, nl_b;      // new levels before IIR
    always_comb begin
        nl_r = fr ? lr : DW'(BL_MAX);  nl_g = fg ? lg : DW'(BL_MAX);  nl_b = fb ? lb : DW'(BL_MAX);
        if (cfg_link) begin nl_r = mn3(nl_r,nl_g,nl_b); nl_g = nl_r; nl_b = nl_r; end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; idx <= '0; first_upd <= 1'b1;
            bl_r <= '0; bl_g <= '0; bl_b <= '0; gn_r <= ONE; gn_g <= ONE; gn_b <= ONE;
            {cr,cg,cb,target} <= '0; {lr,lg,lb} <= '0; {fr,fg,fb} <= '0;
            num <= '0; quo <= '0; rem <= '0; den <= '0; cnt <= '0; ch <= '0;
        end else case (st)
        S_IDLE: if (rotate) begin
                    target <= (npix >> PCT_SHIFT) + 1;
                    {cr,cg,cb} <= '0; {fr,fg,fb} <= '0; idx <= '0; st <= S_SCAN;
                end
        S_SCAN: begin                                  // bins 0..BL_MAX
                    if (!fr) begin cr <= cr + scan_bin[0]; if (cr + scan_bin[0] >= target) begin fr<=1; lr<=idx[DW-1:0]; end end
                    if (!fg) begin cg <= cg + scan_bin[1]; if (cg + scan_bin[1] >= target) begin fg<=1; lg<=idx[DW-1:0]; end end
                    if (!fb) begin cb <= cb + scan_bin[2]; if (cb + scan_bin[2] >= target) begin fb<=1; lb<=idx[DW-1:0]; end end
                    if (idx == BL_MAX) begin idx <= '0; st <= S_LEVEL; end
                    else idx <= idx + 1'b1;
                end
        S_LEVEL: begin
                    next_r <= first_upd ? nl_r : iir(bl_r, nl_r);
                    next_g <= first_upd ? nl_g : iir(bl_g, nl_g);
                    next_b <= first_upd ? nl_b : iir(bl_b, nl_b);
                    first_upd <= 1'b0; ch <= 2'd0; st <= S_UPD;
                end
        S_UPD: begin                                   // load divider for channel ch
                    num <= NW'(MAXV) << GF; quo <= '0; rem <= '0;
                    den <= (DW+1)'(MAXV) - (ch==0 ? next_r : ch==1 ? next_g : next_b);
                    cnt <= NW[$bits(cnt)-1:0]; st <= S_DIV;
                end
        S_DIV: begin
                    logic [DW:0] r2; logic [NW-1:0] q2;
                    r2 = {rem[DW-1:0], num[NW-1]};
                    num <= num << 1;
                    if (r2 >= den) begin rem <= r2 - den; q2 = {quo[NW-2:0],1'b1}; end
                    else           begin rem <= r2;       q2 = {quo[NW-2:0],1'b0}; end
                    quo <= q2; cnt <= cnt - 1'b1;
                    if (cnt == 1) begin
                        logic [GW-1:0] g; g = RESCALE ? GW'(q2) : ONE;
                        case (ch)
                            2'd0: next_gr <= g;
                            2'd1: next_gg <= g;
                            default: begin
                                {gn_r,gn_g,gn_b} <= {next_gr,next_gg,g};
                                {bl_r,bl_g,bl_b} <= {next_r,next_g,next_b};
                            end
                        endcase
                        if (ch == 2) st <= S_IDLE; else begin ch <= ch + 1'b1; st <= S_UPD; end
                    end
                end
        default: st <= S_IDLE;
        endcase
    end
    assign sts_busy = (st != S_IDLE);

    //------------------------------------------------------------------
    // 3. Apply (levels and gains latched at SOF)
    //------------------------------------------------------------------
    logic [DW-1:0] ur, ug, ub, ar, ag, ab;
    logic [GW-1:0] ugr, ugg, ugb, kr, kg, kb;

    // manual mode: gain = MAXV/(MAXV-bl) computed with constant-free reciprocal
    function automatic logic [GW-1:0] rgain(input logic [DW-1:0] bl);
        if (bl == MAXV) return ONE; // every pedestal-subtracted input is zero
        return RESCALE ? GW'(((MAXV << GF) + (MAXV-bl)/2) / (MAXV - bl)) : ONE; // used only on SOF, synthesises to divider: keep cfg static
    endfunction

    always_comb begin
        if (!cfg_enable)     begin ur='0;  ug='0;  ub='0;  ugr=ONE; ugg=ONE; ugb=ONE; end
        else if (cfg_manual) begin ur=cfg_bl_r; ug=cfg_bl_g; ub=cfg_bl_b;
                                   ugr=rgain(cfg_bl_r); ugg=rgain(cfg_bl_g); ugb=rgain(cfg_bl_b); end
        else                 begin ur=bl_r; ug=bl_g; ub=bl_b; ugr=gn_r; ugg=gn_g; ugb=gn_b; end
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin {ar,ag,ab} <= '0; kr <= ONE; kg <= ONE; kb <= ONE; end
        else if (s_valid && s_sof) begin ar<=ur; ag<=ug; ab<=ub; kr<=ugr; kg<=ugg; kb<=ugb; end
    end
    wire [DW-1:0] cbr = s_sof ? ur : ar,  cbg = s_sof ? ug : ag,  cbb = s_sof ? ub : ab;
    wire [GW-1:0] cgr = s_sof ? ugr : kr, cgg = s_sof ? ugg : kg, cgb = s_sof ? ugb : kb;

    function automatic logic [DW-1:0] subz(input logic [DW-1:0] a, b);
        return (a > b) ? a - b : '0;
    endfunction
    function automatic logic [DW-1:0] sat(input logic [DW+GW-1:0] p);
        logic [DW+GW-1:0] t; t = (p + (1 << (GF-1))) >> GF;
        return (t > MAXV) ? DW'(MAXV) : t[DW-1:0];
    endfunction

    logic [DW+GW-1:0] pr, pg, pb;
    always_ff @(posedge clk) begin
        pr <= subz(s_r, cbr) * cgr;  pg <= subz(s_g, cbg) * cgg;  pb <= subz(s_b, cbb) * cgb;
        m_r <= sat(pr); m_g <= sat(pg); m_b <= sat(pb);
    end
    logic v1, sof1, eol1;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin {v1,sof1,eol1,m_valid,m_sof,m_eol} <= '0; end
        else begin
            v1 <= s_valid; sof1 <= s_valid & s_sof; eol1 <= s_valid & s_eol;
            m_valid <= v1; m_sof <= sof1; m_eol <= eol1;
        end
    end
    assign sts_bl_r = bl_r; assign sts_bl_g = bl_g; assign sts_bl_b = bl_b;
endmodule
