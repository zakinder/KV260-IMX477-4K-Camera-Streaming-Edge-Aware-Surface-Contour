//=============================================================================
// rgb_gamma_tone_curve.sv
// Gamma / tone curve for streaming RGB888 video using programmable
// 256-entry look-up tables (LUTs). Place after contrast balance.
//
// * 3 LUTs (R, G, B), each double buffered (2 banks x 256 x 8 bit, BRAM).
//   The active bank is used for video; software writes the other bank
//   through the LUT write port and then pulses cfg_swap. The bank swap
//   happens at the next SOF, so a frame never mixes two curves.
// * cfg_link = 1: the R LUT is used for all channels (same curve, hue
//   preserved; only one LUT needs to be written).
// * Power-up curve loaded from INIT_FILE (see rgb_gamma_tone_curve_model.py
//   to generate: identity, srgb, gamma, scurve, cartoon).
//   File format: 256 lines of 2-digit hex, loaded into both banks of all
//   channels.
// * Latency: 2 clocks (registered BRAM read + output register).
//=============================================================================
module rgb_gamma_tone_curve #(
    parameter int    DW        = 8,
    parameter string INIT_FILE = "gamma_cartoon.hex"
)(
    input  logic          clk,
    input  logic          rst_n,
    // config
    input  logic          cfg_enable,        // 0 = bypass (same latency)
    input  logic          cfg_link,          // 1 = R LUT for all channels
    input  logic          cfg_swap,          // pulse: swap banks at next SOF
    // LUT write port (writes the INACTIVE bank)
    input  logic          lut_we,
    input  logic [1:0]    lut_ch,            // 0 = R, 1 = G, 2 = B, 3 = all
    input  logic [DW-1:0] lut_addr,
    input  logic [DW-1:0] lut_data,
    // status
    output logic          sts_bank,          // active bank
    output logic          sts_swap_pending,
    // video
    input  logic          s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    output logic          m_valid, m_sof, m_eol,
    output logic [DW-1:0] m_r, m_g, m_b
);
    localparam int NB = 1 << DW;

    // address = {bank, value}
    logic [DW-1:0] lr [2*NB], lg [2*NB], lb [2*NB];
    logic [DW-1:0] lr2 [2*NB], lr3 [2*NB];   // copies of R LUT for link mode (G, B read ports)
    initial begin
        logic [DW-1:0] tmp [NB];
        $readmemh(INIT_FILE, tmp);
        for (int i = 0; i < NB; i++) begin
            lr[i] = tmp[i]; lr[NB+i] = tmp[i];
            lr2[i] = tmp[i]; lr2[NB+i] = tmp[i]; lr3[i] = tmp[i]; lr3[NB+i] = tmp[i];
            lg[i] = tmp[i]; lg[NB+i] = tmp[i];
            lb[i] = tmp[i]; lb[NB+i] = tmp[i];
        end
    end

    //------------------------------------------------------------------
    // Bank control
    //------------------------------------------------------------------
    logic bank, pend;
    wire  bank_now = (s_valid && s_sof && pend) ? ~bank : bank;   // SOF pixel uses new bank
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin bank <= 1'b0; pend <= 1'b0; end
        else begin
            if (s_valid && s_sof && pend) begin bank <= ~bank; pend <= 1'b0; end
            if (cfg_swap) pend <= 1'b1;
        end
    assign sts_bank = bank;
    assign sts_swap_pending = pend;

    //------------------------------------------------------------------
    // LUT write (inactive bank) and read
    //------------------------------------------------------------------
    // A simultaneous swap and write targets the bank inactive for this pixel.
    wire [DW:0] waddr = {~bank_now, lut_addr};
    always_ff @(posedge clk) begin
        if (lut_we && (lut_ch == 2'd0 || lut_ch == 2'd3)) lr[waddr] <= lut_data;
        if (lut_we && (lut_ch == 2'd1 || lut_ch == 2'd3)) lg[waddr] <= lut_data;
        if (lut_we && (lut_ch == 2'd2 || lut_ch == 2'd3)) lb[waddr] <= lut_data;
    end

    logic [DW-1:0] qr, qg, qb, qgl, qbl;   // qgl/qbl: G,B looked up in R LUT (link)
    logic [DW-1:0] r1, g1, b1;
    logic          en1, link1;
    // R LUT needs 3 read ports when linked -> use dedicated copies:
    // lg / lb hold their own curves; for link mode we read lr with G/B values
    // via two extra read ports (true dual-port BRAM gives 2; 3rd is a copy).
    always_ff @(posedge clk) begin
        if (lut_we && (lut_ch == 2'd0 || lut_ch == 2'd3)) begin lr2[waddr] <= lut_data; lr3[waddr] <= lut_data; end
    end

    always_ff @(posedge clk) begin
        qr  <= lr [{bank_now, s_r}];
        qg  <= lg [{bank_now, s_g}];
        qb  <= lb [{bank_now, s_b}];
        qgl <= lr2[{bank_now, s_g}];
        qbl <= lr3[{bank_now, s_b}];
        r1 <= s_r; g1 <= s_g; b1 <= s_b; en1 <= cfg_enable; link1 <= cfg_link;
    end
    always_ff @(posedge clk) begin
        m_r <= en1 ? qr : r1;
        m_g <= en1 ? (link1 ? qgl : qg) : g1;
        m_b <= en1 ? (link1 ? qbl : qb) : b1;
    end

    logic [1:0] v, sf, el;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin v <= '0; sf <= '0; el <= '0; end
        else begin v <= {v[0], s_valid}; sf <= {sf[0], s_valid & s_sof}; el <= {el[0], s_valid & s_eol}; end
    assign m_valid = v[1]; assign m_sof = sf[1]; assign m_eol = el[1];
endmodule
