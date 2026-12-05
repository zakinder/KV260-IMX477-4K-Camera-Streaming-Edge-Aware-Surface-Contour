//=============================================================================
// rgb_colour_correction_colour_matrix.sv
// 3x3 colour correction matrix (CCM) + offsets for streaming RGB888 video.
// Place after rgb_colour_balance (white must be neutral before the CCM).
//
//   | R' |   | c00 c01 c02 |   | R |   | o0 |
//   | G' | = | c10 c11 c12 | x | G | + | o1 |
//   | B' |   | c20 c21 c22 |   | B |   | o2 |
//
//   Coefficients : signed Q5.10  (16 bit, 1.0 = 1024, range -32 .. +31.999)
//   Offsets      : signed 10 bit, in 8-bit pixel units (-512 .. +511)
//   Each row should sum to 1.0 (1024) so neutral greys stay neutral.
//
// Coefficient sources (cfg_sel):
//   0 = identity (bypass, same latency)
//   1 = user registers cfg_c / cfg_o (load from calibration)
//   2 = built-in DEFAULT_CCM parameter (example "vivid" matrix, NOT a
//       calibrated IMX477 matrix - replace after calibration)
// All coefficients are latched at SOF: a frame never mixes two matrices.
// Latency: 3 clocks (multiply -> add -> round/saturate).
//=============================================================================
module rgb_colour_correction_colour_matrix #(
    parameter int DW = 8,
    parameter int CF = 10,                         // coefficient fraction bits
    parameter int CW = 16,                         // coefficient width
    parameter int OW = 10,                         // offset width
    // row-major c00..c22, each row sums to 1024
    parameter logic signed [CW-1:0] DEFAULT_CCM [9] = '{
        16'sd1536, -16'sd358,  -16'sd154,          //  1.50 -0.35 -0.15
       -16'sd256,   16'sd1485, -16'sd205,          // -0.25  1.45 -0.20
       -16'sd102,  -16'sd461,   16'sd1587 }        // -0.10 -0.45  1.55
)(
    input  logic                  clk,
    input  logic                  rst_n,
    // config
    input  logic [1:0]            cfg_sel,
    input  logic signed [CW-1:0]  cfg_c [9],       // row-major
    input  logic signed [OW-1:0]  cfg_o [3],
    // status
    output logic [31:0]           sts_clip_count,  // clipped channels, last frame
    // video in
    input  logic                  s_valid, s_sof, s_eol,
    input  logic [DW-1:0]         s_r, s_g, s_b,
    // video out
    output logic                  m_valid, m_sof, m_eol,
    output logic [DW-1:0]         m_r, m_g, m_b
);
    localparam logic signed [CW-1:0] ONE = CW'(1) <<< CF;
    localparam int PW = DW + CW + 1;               // product width
    localparam int SW = PW + 2;                    // sum of 3 products + offset

    //------------------------------------------------------------------
    // Coefficient selection, latched at start of frame
    //------------------------------------------------------------------
    logic signed [CW-1:0] sel_c [9], act_c [9], use_c [9];
    logic signed [OW-1:0] sel_o [3], act_o [3], use_o [3];
    always_comb begin
        for (int i = 0; i < 9; i++) begin
            case (cfg_sel)
              2'd1:    sel_c[i] = cfg_c[i];
              2'd2:    sel_c[i] = DEFAULT_CCM[i];
              default: sel_c[i] = (i % 4 == 0) ? ONE : '0;
            endcase
        end
        for (int i = 0; i < 3; i++) sel_o[i] = (cfg_sel == 2'd1) ? cfg_o[i] : '0;
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < 9; i++) act_c[i] <= (i % 4 == 0) ? ONE : '0;
            for (int i = 0; i < 3; i++) act_o[i] <= '0;
        end else if (s_valid && s_sof) begin
            act_c <= sel_c; act_o <= sel_o;
        end
    end
    always_comb begin                                // SOF pixel uses new matrix
        use_c = (s_valid && s_sof) ? sel_c : act_c;
        use_o = (s_valid && s_sof) ? sel_o : act_o;
    end

    //------------------------------------------------------------------
    // Stage 1: 9 multiplies (DSP48 friendly: 9 x 18-bit signed)
    //------------------------------------------------------------------
    logic signed [PW-1:0] p [9];
    logic signed [OW-1:0] o1 [3];
    logic signed [DW:0]   x [3];
    assign x[0] = $signed({1'b0, s_r});
    assign x[1] = $signed({1'b0, s_g});
    assign x[2] = $signed({1'b0, s_b});
    always_ff @(posedge clk) begin
        for (int r = 0; r < 3; r++)
            for (int c = 0; c < 3; c++)
                p[r*3+c] <= use_c[r*3+c] * x[c];
        o1 <= use_o;
    end

    //------------------------------------------------------------------
    // Stage 2: row sums + offset + rounding
    //------------------------------------------------------------------
    logic signed [SW-1:0] s [3];
    always_ff @(posedge clk)
        for (int r = 0; r < 3; r++)
            s[r] <= p[r*3] + p[r*3+1] + p[r*3+2]
                  + (SW'(o1[r]) <<< CF) + (SW'(1) <<< (CF-1));

    //------------------------------------------------------------------
    // Stage 3: shift + saturate to 0..255
    //------------------------------------------------------------------
    function automatic logic [DW-1:0] sat(input logic signed [SW-1:0] v, output logic clip);
        logic signed [SW-1:0] t; t = v >>> CF;
        clip = 1'b0;
        if (t < 0)                    begin clip = 1'b1; return '0; end
        else if (t > (1 << DW) - 1)   begin clip = 1'b1; return {DW{1'b1}}; end
        else                          return t[DW-1:0];
    endfunction
    logic [2:0] clip3;
    always_ff @(posedge clk) begin
        logic c0, c1, c2;
        m_r <= sat(s[0], c0); m_g <= sat(s[1], c1); m_b <= sat(s[2], c2);
        clip3 <= {c0, c1, c2};
    end

    //------------------------------------------------------------------
    // Sync pipeline + clip statistics
    //------------------------------------------------------------------
    logic [2:0] v, sf, el;
    logic [31:0] clip_cnt;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin v <= '0; sf <= '0; el <= '0; clip_cnt <= '0; sts_clip_count <= '0; end
        else begin
            v  <= {v[1:0],  s_valid};
            sf <= {sf[1:0], s_valid & s_sof};
            el <= {el[1:0], s_valid & s_eol};
            if (m_valid) begin
                if (m_sof) begin sts_clip_count <= clip_cnt; clip_cnt <= 32'(clip3[0]+clip3[1]+clip3[2]); end
                else clip_cnt <= clip_cnt + clip3[0] + clip3[1] + clip3[2];
            end
        end
    end
    assign m_valid = v[2];
    assign m_sof   = sf[2];
    assign m_eol   = el[2];
endmodule
