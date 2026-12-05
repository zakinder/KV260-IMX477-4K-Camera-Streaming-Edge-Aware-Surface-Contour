// Normalized 5x5 binomial smoother. Each spatial tap already has the required
// spacing. Reject taps whose RGB differs by more than 24 in any channel.
// Produces a rounded RGB average in five enabled clocks.
module matte_range_filter (
    input  wire         aclk, advance,
    input  wire [599:0] taps,
    output wire [23:0]  rgb
);
    function automatic bit near_center(input [23:0] a, input [23:0] b);
        reg signed [8:0] delta;
        integer ch;
        begin
            near_center = 1'b1;
            for (ch=0; ch<3; ch=ch+1) begin
                delta = $signed({1'b0,a[8*ch +:8]}) - $signed({1'b0,b[8*ch +:8]});
                if (delta < -9'sd24 || delta > 9'sd24) near_center = 1'b0;
            end
        end
    endfunction

    // Stages 1 and 2. Gate the taps and sum each row with weights 1,4,6,4,1.
    reg [23:0] sample [0:24];
    reg [24:0] accepted;
    reg [4:0] row_weight [0:4];
    reg [11:0] row_sum [0:4][0:2];
    genvar k, r, c;
    generate
        for (k=0; k<25; k=k+1) begin : gate
            wire [23:0] pixel = taps[24*k +:24];
            wire keep = near_center(pixel,taps[24*12 +:24]);
            always @(posedge aclk)
                if (advance) begin
                    accepted[k] <= keep;
                    sample[k] <= keep ? pixel : 24'b0;
                end
        end
        for (r=0; r<5; r=r+1) begin : row
            wire [4:0] keep = accepted[5*r +:5];
            always @(posedge aclk)
                if (advance)
                    row_weight[r] <= {4'b0,keep[0]} + {2'b0,keep[1],2'b0} +
                        {2'b0,keep[2],2'b0} + {3'b0,keep[2],1'b0} +
                        {2'b0,keep[3],2'b0} + {4'b0,keep[4]};
            for (c=0; c<3; c=c+1) begin : channel
                wire [7:0] a=sample[5*r+0][c*8 +:8], b=sample[5*r+1][c*8 +:8],
                           d=sample[5*r+3][c*8 +:8], e=sample[5*r+4][c*8 +:8];
                wire [7:0] mid=sample[5*r+2][c*8 +:8];
                always @(posedge aclk)
                    if (advance)
                        row_sum[r][c] <= {4'b0,a} + {2'b0,b,2'b0} + {2'b0,mid,2'b0} +
                                         {3'b0,mid,1'b0} + {2'b0,d,2'b0} + {4'b0,e};
            end
        end
    endgenerate

    // Stage 3. Apply the vertical weights. The center is always present, so
    // total_weight ranges from 36 through 256 and total_rgb is at most 65280.
    reg [8:0] total_weight;
    always @(posedge aclk)
        if (advance)
            total_weight <= {4'b0,row_weight[0]} + {2'b0,row_weight[1],2'b0} +
                            {2'b0,row_weight[2],2'b0} + {3'b0,row_weight[2],1'b0} +
                            {2'b0,row_weight[3],2'b0} + {4'b0,row_weight[4]};

    // Every entry is an elaboration-time constant. Address 0 represents 256.
    wire [18:0] reciprocal_rom [0:255];
    generate
        for (k=0; k<256; k=k+1) begin : recip
            localparam integer DIVISOR = k < 36 ? 256 : k;
            assign reciprocal_rom[k] = 19'((16777216 + DIVISOR - 1) / DIVISOR);
        end
    endgenerate
    reg [18:0] reciprocal;
    always @(posedge aclk)
        if (advance) reciprocal <= reciprocal_rom[total_weight[7:0]];

    generate
        for (c=0; c<3; c=c+1) begin : normalize
            reg [15:0] total_rgb, rounded;
            always @(posedge aclk)
                if (advance) begin
                    total_rgb <= {4'b0,row_sum[0][c]} + {2'b0,row_sum[1][c],2'b0} +
                                 {2'b0,row_sum[2][c],2'b0} + {3'b0,row_sum[2][c],1'b0} +
                                 {2'b0,row_sum[3][c],2'b0} + {4'b0,row_sum[4][c]};
                    rounded <= total_rgb + {8'b0,total_weight[8:1]};
                end
            // Stages 4 and 5 implement exact unsigned rounded division. Since
            // rounded<65536, rounding 2^24/d upward changes the product after
            // scaling by less than 1/256, smaller than a quotient remainder step.
            wire [34:0] product = rounded * reciprocal;
            reg [7:0] result;
            always @(posedge aclk)
                if (advance) result <= product[31:24];
            assign rgb[8*c +:8] = result;
        end
    endgenerate
endmodule
