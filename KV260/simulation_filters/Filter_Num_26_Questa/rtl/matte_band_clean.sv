// Median band by brightness. Carry the original RGB through both passes so
// that all output pixels retain an actual palette color.
module matte_median5 (
    input  wire         aclk,
    input  wire         advance,
    input  wire [169:0] samples,   // five {R+2G+B, RGB} words, low word first
    output reg  [33:0]  median
);
    // Sort ties by the original left-to-right order of the four outer taps.
    // The middle tap wins whenever its brightness is the median brightness.
    function automatic [35:0] ranked(input [33:0] sample, input [1:0] order);
        ranked = {sample[33:24], order, sample[23:0]};
    endfunction
    function automatic [35:0] earlier(input [35:0] a, b);
        earlier = (a[35:24] < b[35:24]) ? a : b;
    endfunction
    function automatic [35:0] later(input [35:0] a, b);
        later = (a[35:24] < b[35:24]) ? b : a;
    endfunction
    wire [35:0] a = ranked(samples[0+:34],2'd0);
    wire [35:0] b = ranked(samples[34+:34],2'd1);
    wire [35:0] d = ranked(samples[102+:34],2'd2);
    wire [35:0] e = ranked(samples[136+:34],2'd3);
    reg [35:0] left_lo, left_hi, right_lo, right_hi, inner_a, inner_b;
    reg [33:0] center_1, center_2;
    wire [35:0] lower_middle = earlier(inner_a,inner_b);
    wire [35:0] upper_middle = later(inner_a,inner_b);
    always @(posedge aclk) if (advance) begin
        left_lo <= earlier(a,b);
        left_hi <= later(a,b);
        right_lo <= earlier(d,e);
        right_hi <= later(d,e);
        center_1 <= samples[68+:34];
        inner_a <= later(left_lo,right_lo);
        inner_b <= earlier(left_hi,right_hi);
        center_2 <= center_1;
        if (center_2[33:24] < lower_middle[35:26])
            median <= {lower_middle[35:26],lower_middle[23:0]};
        else if (center_2[33:24] > upper_middle[35:26])
            median <= {upper_middle[35:26],upper_middle[23:0]};
        else
            median <= center_2;
    end
endmodule

module matte_band_clean #(
    parameter bit TEXTURE_AWARE = 1'b0
) (
    input  wire         aclk,
    input  wire         advance,
    input  wire [599:0] taps,
    output wire [23:0]  color
);
    function automatic [33:0] tag_color(input [23:0] rgb);
        reg [9:0] brightness;
        begin
            brightness = {2'b00,rgb[23:16]} + {1'b0,rgb[15:8],1'b0} + {2'b00,rgb[7:0]};
            tag_color = {brightness,rgb};
        end
    endfunction
    wire [169:0] row_medians;
    for (genvar y=0; y<5; y=y+1) begin : row
        reg [169:0] tagged_row;
        for (genvar x=0; x<5; x=x+1) begin : col
            always @(posedge aclk)
                if (advance)
                    tagged_row[34*x+:34] <= tag_color(taps[24*(5*y+x)+:24]);
        end
        matte_median5 row_median (.aclk(aclk), .advance(advance),
            .samples(tagged_row), .median(row_medians[34*y+:34]));
    end
    wire [33:0] selected;
    matte_median5 column_median (.aclk(aclk), .advance(advance),
        .samples(row_medians), .median(selected));
    // Optional research mode. R+2G+B span over the same 25 sparse taps.
    // Dark centers use a lower threshold: preserve dark textured structure.
    // Seven enabled-clock registers align center and decision with median.
    generate if (TEXTURE_AWARE) begin : texture_mode
        integer k;
        reg [9:0] lo, hi, lum;
        wire [33:0] center_tag = tag_color(taps[288+:24]);
        reg [23:0] center_pipe [0:6];
        reg [6:0] keep_pipe;
        integer i;
        always @* begin
            lo = 10'd1020;
            hi = 10'd0;
            lum = 10'd0;
            for (k=0;k<25;k=k+1) begin
                lum = {2'b0,taps[24*k+16+:8]} + {1'b0,taps[24*k+8+:8],1'b0} + {2'b0,taps[24*k+:8]};
                if (lum < lo) lo = lum;
                if (lum > hi) hi = lum;
            end
        end
        always @(posedge aclk) if (advance) begin
            center_pipe[0] <= center_tag[23:0];
            keep_pipe[0] <= (hi-lo) >= (center_tag[33:24] < 10'd320 ? 10'd160 : 10'd256);
            for (i=1;i<7;i=i+1) begin
                center_pipe[i] <= center_pipe[i-1];
                keep_pipe[i] <= keep_pipe[i-1];
            end
        end
        assign color = keep_pipe[6] ? center_pipe[6] : selected[23:0];
    end else begin : baseline_mode
        assign color = selected[23:0];
    end endgenerate
endmodule
