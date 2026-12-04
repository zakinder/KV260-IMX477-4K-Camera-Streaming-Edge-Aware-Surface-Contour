// Gated binomial luma smoothing, followed by a uniform 17-code quantizer.
// Returns RGB in three enabled clocks, aligned to the portrait mean pipeline.
module matte_chart_pregrade (
    input  wire          aclk, advance,
    input  wire [599:0]  taps,
    output reg  [23:0]   rgb
);
    wire [199:0] lumas;
    genvar k;
    generate
        for (k=0; k<25; k=k+1) begin : tap
            wire [23:0] p = taps[24*k +:24];
            wire [9:0] y4 = {2'b0,p[23:16]} + {1'b0,p[15:8],1'b0} +
                            {2'b0,p[7:0]} + 10'd2;
            assign lumas[8*k +:8] = y4[9:2];
        end
    endgenerate
    wire [7:0] smooth;
    matte_binomial5 filter (.aclk(aclk), .advance(advance), .taps(lumas), .filtered(smooth));
    reg [23:0] center1, center2;
    reg [7:0] luma1, luma2;
    always @(posedge aclk)
        if (advance) begin
            center1 <= taps[12*24 +:24]; center2 <= center1;
            luma1 <= lumas[12*8 +:8];    luma2 <= luma1;
        end

    wire signed [8:0] diff = $signed({1'b0,smooth}) - $signed({1'b0,luma2});
    wire [7:0] selected = (diff >= -9'sd2 && diff <= 9'sd2) ? smooth : luma2;
    // For n=16*h+l, n-17*h=l-h. Pick the nearest nibble, then multiply
    // by 17 by repeating that nibble. There are 16 levels from 0 to 255.
    wire signed [5:0] remainder = $signed({2'b0,selected[3:0]}) -
                                  $signed({2'b0,selected[7:4]});
    wire [3:0] grade = remainder > 6'sd8 ? selected[7:4]+4'd1 :
                       remainder < -6'sd8 ? selected[7:4]-4'd1 : selected[7:4];
    wire signed [8:0] offset = $signed({1'b0,grade,grade}) - $signed({1'b0,luma2});
    generate
        for (k=0; k<3; k=k+1) begin : channel
            wire signed [9:0] adjusted =
                $signed({2'b0,center2[8*k +:8]}) + $signed({offset[8],offset});
            always @(posedge aclk)
                if (advance)
                    rgb[k*8 +:8] <= adjusted < 0 ? 8'd0 :
                        adjusted > 10'sd255 ? 8'd255 : adjusted[7:0];
        end
    endgenerate
endmodule
