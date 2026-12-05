// Four clock-enabled stages reproduce the full-range, 8-bit JPEG color
// conversion used by the chart preview. Only RGB/YCbCr conversions are
// modeled. Each output channel is clipped to [0,255] after the inverse.
module matte_jpeg_color (
    input  wire        aclk,
    input  wire        advance,
    input  wire [23:0] rgb,
    output reg  [23:0] color
);
    wire [7:0] r = rgb[23:16], g = rgb[15:8], b = rgb[7:0];
    wire signed [8:0] r_minus_g = $signed({1'b0, r}) - $signed({1'b0, g});
    wire signed [8:0] b_minus_g = $signed({1'b0, b}) - $signed({1'b0, g});

    reg [7:0] green1;
    reg signed [8:0] rg1, bg1;
    reg signed [23:0] yr1, yb1, cb_r1, cr_b1;
    always @(posedge aclk) if (advance) begin
        green1 <= g;
        rg1 <= r_minus_g;
        bg1 <= b_minus_g;
        yr1   <= r_minus_g * 16'sd19595;
        yb1   <= b_minus_g * 16'sd7471;
        cb_r1 <= r_minus_g * -24'sd11059;
        cr_b1 <= b_minus_g * -24'sd5329;
    end

    // Factoring out G preserves the exact coefficients while avoiding
    // multiplications by 38470, -21709, and -27439.
    wire signed [25:0] sum_y = $signed({2'b00, green1, 16'b0})
                             + {{2{yr1[23]}}, yr1} + {{2{yb1[23]}}, yb1} + 26'sd32768;
    wire signed [24:0] sum_cb = $signed({bg1[8], bg1, 15'b0})
                              + $signed({cb_r1[23], cb_r1}) + 25'sd32767;
    wire signed [24:0] sum_cr = $signed({rg1[8], rg1, 15'b0})
                              + $signed({cr_b1[23], cr_b1}) + 25'sd32767;
    reg [7:0] y2;
    reg signed [7:0] cb2, cr2;
    always @(posedge aclk) if (advance) begin
        y2  <= sum_y[23:16];
        cb2 <= sum_cb[23:16];
        cr2 <= sum_cr[23:16];
    end

    reg [7:0] y3;
    reg signed [24:0] r3, g_cb3, g_cr3, b3;
    always @(posedge aclk) if (advance) begin
        y3 <= y2;
        r3    <= cr2 * 18'sd91881;
        g_cb3 <= cb2 * -25'sd22554;
        g_cr3 <= cr2 * -25'sd46802;
        b3    <= cb2 * 18'sd116130;
    end

    function automatic [7:0] clip_rgb(input signed [9:0] value);
        if (value < 0) clip_rgb = 8'd0;
        else if (value > 10'sd255) clip_rgb = 8'd255;
        else clip_rgb = value[7:0];
    endfunction

    wire signed [25:0] y_round = $signed({2'b00, y3, 16'b0}) + 26'sd32768;
    wire signed [25:0] out_r = y_round + $signed({r3[24], r3});
    wire signed [25:0] out_g = y_round + $signed({g_cb3[24], g_cb3}) + $signed({g_cr3[24], g_cr3});
    wire signed [25:0] out_b = y_round + $signed({b3[24], b3});
    always @(posedge aclk) if (advance)
        color <= {clip_rgb(out_r[25:16]), clip_rgb(out_g[25:16]), clip_rgb(out_b[25:16])};
endmodule
