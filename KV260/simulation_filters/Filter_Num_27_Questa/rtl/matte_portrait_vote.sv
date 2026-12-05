// Stabilize fine portrait bands in the inner 3x3 of a dense 5x5 window.
// A color with four or more votes wins. In low-consensus neighborhoods
// use a median by brightness across each row, then down the three rows.
module matte_portrait_vote #(parameter bit RECONSTRUCT = 0) (
    input wire aclk, advance,
    input wire [599:0] taps,
    output reg [23:0] color
);
    function automatic [33:0] tagged_rgb(input [23:0] rgb);
        reg [9:0] brightness;
        begin
            brightness = {2'b00,rgb[23:16]} + {1'b0,rgb[15:8],1'b0} + {2'b00,rgb[7:0]};
            tagged_rgb = {brightness,rgb};
        end
    endfunction

    // Prefer the center when it has median brightness, then the first tap.
    function automatic [33:0] median3(input [33:0] a, b, c);
        reg [9:0] x, y, z;
        begin
            x = a[33:24]; y = b[33:24]; z = c[33:24];
            if ((x <= y && y <= z) || (z <= y && y <= x)) median3 = b;
            else if ((y <= x && x <= z) || (z <= x && x <= y)) median3 = a;
            else median3 = c;
        end
    endfunction

    // Score comprises the four-bit vote count and a two-bit spatial priority.
    // Equal counts prefer center, then axial taps, then corners. In the
    // same class the first tap in raster order wins.
    function automatic [29:0] best(input [29:0] a,b);
        best = a[29:24] >= b[29:24] ? a : b;
    endfunction

    wire [23:0] sample_rgb [0:8];
    reg [33:0] tagged0 [0:8];
    reg [29:0] score1 [0:8], row_best2 [0:2], winner3;
    reg [33:0] row_median1 [0:2];
    reg [33:0] median2;
    reg [23:0] median3_rgb;
    for (genvar i=0; i<9; i=i+1) begin : sample
        localparam integer TAP = 5*(1+i/3)+1+i%3;
        localparam [1:0] PRIORITY = i==4 ? 2'd2 : ((i%2)==1 ? 2'd1 : 2'd0);
        assign sample_rgb[i] = taps[TAP*24 +: 24];
        reg [8:0] matches0;
        for (genvar j=0; j<9; j=j+1) begin : vote
            always @(posedge aclk) if (advance)
                matches0[j] <= sample_rgb[i] == sample_rgb[j];
        end
        wire [3:0] count = 4'(matches0[0]) + 4'(matches0[1]) + 4'(matches0[2]) +
                           4'(matches0[3]) + 4'(matches0[4]) + 4'(matches0[5]) +
                           4'(matches0[6]) + 4'(matches0[7]) + 4'(matches0[8]);
        always @(posedge aclk) if (advance) begin
            tagged0[i] <= tagged_rgb(sample_rgb[i]);
            score1[i] <= {count,PRIORITY,tagged0[i][23:0]};
        end
    end
    for (genvar r=0; r<3; r=r+1) begin : row
        always @(posedge aclk) if (advance) begin
            row_median1[r] <= median3(tagged0[3*r], tagged0[3*r+1], tagged0[3*r+2]);
            row_best2[r] <= best(best(score1[3*r], score1[3*r+1]), score1[3*r+2]);
        end
    end
    always @(posedge aclk) if (advance) begin
        median2 <= median3(row_median1[0], row_median1[1], row_median1[2]);
        winner3 <= best(best(row_best2[0],row_best2[1]),row_best2[2]);
        median3_rgb <= median2[23:0];
    end

    if (!RECONSTRUCT) begin : original_vote
        always @(posedge aclk) if (advance)
            color <= winner3[29:26] >= 4'd4 ? winner3[23:0] : median3_rgb;
    end else begin : reconstruction
        // The winner is available after four enabled edges. Match its latency
        // with the center, the center's support, and a rounded axial average.
        reg [23:0] center2, center3;
        reg weak_center2, weak_center3;
        reg [23:0] blend0, blend1, blend2, blend3;
        wire [2:0] compatible;
        for (genvar c=0; c<3; c=c+1) begin : component
            wire [7:0] center = sample_rgb[4][8*c +: 8];
            wire [10:0] sum = {1'b0,center,2'b0}
                + 11'(sample_rgb[1][8*c +: 8]) + 11'(sample_rgb[3][8*c +: 8])
                + 11'(sample_rgb[5][8*c +: 8]) + 11'(sample_rgb[7][8*c +: 8]) + 11'd4;
            always @(posedge aclk) if (advance) blend0[8*c +: 8] <= sum[10:3];
            wire [7:0] a = center3[8*c +: 8];
            wire [7:0] b = winner3[8*c +: 8];
            assign compatible[c] = a >= b ? a-b <= 8'd64 : b-a <= 8'd64;
        end
        always @(posedge aclk) if (advance) begin
            center2 <= score1[4][23:0];
            center3 <= center2;
            weak_center2 <= score1[4][29:26] <= 4'd2;
            weak_center3 <= weak_center2;
            blend1 <= blend0;
            blend2 <= blend1;
            blend3 <= blend2;
            if (winner3[29:26] >= 4'd5 && (&compatible))
                color <= winner3[23:0];
            else if (winner3[29:26] <= 4'd3 && weak_center3)
                color <= blend3;
            else
                color <= center3;
        end
    end
endmodule
