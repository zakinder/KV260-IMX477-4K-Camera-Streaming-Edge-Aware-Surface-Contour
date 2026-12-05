// RGB888 in, one pixel per clock. The 12 registers align the result with the
// parallel gamma (2), local contrast (6) and saturation (4) stages, gaps included.
module rgb_reference_grade #(
    parameter string INIT_FILE = "reference_balance.hex"
)(
    input  logic        clk,
    input  logic [7:0]  s_r, s_g, s_b,
    output logic [23:0] m_rgb
);
    // 17 luminance knots, 9 R-G knots and 9 G-B knots. The ROM stores
    // signed residuals biased by 128 in RRGGBB order.
    logic [23:0] lut [0:1376];
    initial $readmemh(INIT_FILE, lut);

    typedef struct packed {
        logic [4:0] fraction;
        logic [6:0] stride;
    } axis_t;

    function automatic logic [7:0] opponent(input logic [7:0] a, b);
        logic signed [9:0] shifted;
        shifted = $signed({2'b00,a}) - $signed({2'b00,b}) + 10'sd32;
        if (shifted <= 0) return 8'd0;
        if (shifted >= 64) return 8'd128;
        return {shifted[6:0],1'b0};
    endfunction

    function automatic logic [7:0] corrected(input logic [7:0] source, offset);
        logic signed [9:0] result;
        result = $signed({2'b00,source}) + $signed({2'b00,offset}) - 10'sd128;
        if (result < 0) return 8'd0;
        if (result > 255) return 8'd255;
        return result[7:0];
    endfunction

    logic [7:0] y1, u1, v1;
    logic [10:0] base2, address3 [4];
    axis_t largest2, smallest2;
    logic [4:0] middle2, weight3 [4], weight4 [4];
    logic [23:0] corner4 [4];
    logic [11:0] product5 [4][3], pair6 [2][3];
    logic [7:0] offset7 [3];
    logic [23:0] source_delay [7], mapped [5];

    always_ff @(posedge clk) begin
        logic [15:0] luma_sum;
        logic [2:0] iu, iv;
        axis_t first, middle, last, swap;

        luma_sum = 16'd77*s_r + 16'd150*s_g + 16'd29*s_b + 16'd128;
        y1 <= luma_sum[15:8];
        u1 <= opponent(s_r,s_g);
        v1 <= opponent(s_g,s_b);

        // At either upper opponent endpoint use the last cell, fraction 16.
        iu = u1[7] ? 3'd7 : u1[6:4];
        iv = v1[7] ? 3'd7 : v1[6:4];
        base2 <= 11'd81 * y1[7:4] + 11'd9 * iu + 11'(iv);
        first  = {{1'b0,y1[3:0]},7'd81};
        middle = {{u1[7],u1[3:0]},7'd9};
        last   = {{v1[7],v1[3:0]},7'd1};
        if (first.fraction < middle.fraction) begin swap = first; first = middle; middle = swap; end
        if (middle.fraction < last.fraction) begin swap = middle; middle = last; last = swap; end
        if (first.fraction < middle.fraction) begin swap = first; first = middle; middle = swap; end
        largest2 <= first;
        middle2 <= middle.fraction;
        smallest2 <= last;

        address3[0] <= base2;
        address3[1] <= base2 + 11'(largest2.stride);
        address3[2] <= base2 + 11'd91 - 11'(smallest2.stride);
        address3[3] <= base2 + 11'd91;
        weight3[0] <= 5'd16 - largest2.fraction;
        weight3[1] <= largest2.fraction - middle2;
        weight3[2] <= middle2 - smallest2.fraction;
        weight3[3] <= smallest2.fraction;

        for (int k=0; k<4; k++) begin
            corner4[k] <= lut[address3[k]];
            weight4[k] <= weight3[k];
            for (int c=0; c<3; c++)
                product5[k][c] <= corner4[k][23-8*c -: 8] * weight4[k];
        end
        for (int c=0; c<3; c++) begin
            logic [11:0] rounded;
            pair6[0][c] <= product5[0][c] + product5[1][c];
            pair6[1][c] <= product5[2][c] + product5[3][c];
            rounded = pair6[0][c] + pair6[1][c] + 12'd8;
            offset7[c] <= rounded[11:4];
            mapped[0][23-8*c -: 8] <= corrected(source_delay[6][23-8*c -: 8],offset7[c]);
        end
        source_delay[0] <= {s_r,s_g,s_b};
        for (int i=1; i<7; i++) source_delay[i] <= source_delay[i-1];
        for (int i=1; i<5; i++) mapped[i] <= mapped[i-1];
    end
    assign m_rgb = mapped[4];
endmodule
