// Two enabled clocks. Shift/add only; round once after the 2-D convolution.
module matte_binomial5 (
    input  wire         aclk, advance,
    input  wire [199:0] taps,
    output reg  [7:0]   filtered
);
    reg [11:0] row_sum [0:4];
    genvar r;
    generate
        for (r=0; r<5; r=r+1) begin : row
            wire [7:0] a=taps[(5*r+0)*8 +:8], b=taps[(5*r+1)*8 +:8],
                       c=taps[(5*r+2)*8 +:8], d=taps[(5*r+3)*8 +:8],
                       e=taps[(5*r+4)*8 +:8];
            // 1,4,6,4,1 sums to 16.
            always @(posedge aclk)
                if (advance)
                    row_sum[r] <= {4'b0,a} + {2'b0,b,2'b0} +
                                  {2'b0,c,2'b0} + {3'b0,c,1'b0} +
                                  {2'b0,d,2'b0} + {4'b0,e};
        end
    endgenerate
    wire [15:0] rounded = 16'd128 + {4'b0,row_sum[0]} + {2'b0,row_sum[1],2'b0} +
                          {2'b0,row_sum[2],2'b0} + {3'b0,row_sum[2],1'b0} +
                          {2'b0,row_sum[3],2'b0} + {4'b0,row_sum[4]};
    always @(posedge aclk)
        if (advance) filtered <= rounded[15:8];
endmodule
