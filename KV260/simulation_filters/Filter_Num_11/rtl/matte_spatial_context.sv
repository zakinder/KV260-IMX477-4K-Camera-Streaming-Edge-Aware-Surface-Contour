// Midrange material and contour descriptors from the second 5x5 lattice.
// fine_rgb is the dense mean for the same pixel, three enabled edges after
// taps. All outputs correspond to taps seven enabled edges later.
module matte_spatial_context (
    input  wire               aclk,
    input  wire               advance,
    input  wire [599:0]       taps,
    input  wire [23:0]        fine_rgb,
    output reg  [23:0]        mean_rgb,
    output reg  [23:0]        guided_rgb,
    output reg  [7:0]         span_luma,
    output reg signed [12:0]  horizontal_delta,
    output reg signed [12:0]  vertical_delta
);
    function automatic [7:0] mean25(input [12:0] sum);
        reg [12:0] rounded;
        reg [25:0] scaled;
        begin
            // Exact round-to-nearest for the full sum range, 0..6375.
            rounded = sum + 13'd12;
            scaled = rounded * 13'd5243;
            mean25 = scaled[24:17];
        end
    endfunction
    function automatic [7:0] min2(input [7:0] a, input [7:0] b);
        min2 = a < b ? a : b;
    endfunction
    function automatic [7:0] max2(input [7:0] a, input [7:0] b);
        max2 = a > b ? a : b;
    endfunction
    function automatic [7:0] min5(input [7:0] a,b,c,d,e);
        min5 = min2(min2(a,b),min2(min2(c,d),e));
    endfunction
    function automatic [7:0] max5(input [7:0] a,b,c,d,e);
        max5 = max2(max2(a,b),max2(max2(c,d),e));
    endfunction
    function automatic [10:0] sum5(input [7:0] a,b,c,d,e);
        sum5 = {3'b0,a} + {3'b0,b} + {3'b0,c} + {3'b0,d} + {3'b0,e};
    endfunction
    function automatic [12:0] sum_rows(input [10:0] a,b,c,d,e);
        sum_rows = {2'b0,a} + {2'b0,b} + {2'b0,c} + {2'b0,d} + {2'b0,e};
    endfunction

    reg [599:0] delay1, delay2, aligned_taps;
    always @(posedge aclk)
        if (advance) begin
            delay1 <= taps;
            delay2 <= delay1;
            aligned_taps <= delay2;
        end

    wire [8:0] bounds_low [0:2], bounds_high [0:2];
    genvar c, y, x;
    generate
        for (c=0; c<3; c=c+1) begin : guide_range
            wire [8:0] center = {1'b0,fine_rgb[c*8 +: 8]};
            assign bounds_low[c] = center < 9'd24 ? 9'd0 : center - 9'd24;
            assign bounds_high[c] = center + 9'd24;
        end
    endgenerate
    reg [23:0] guide_sample [0:24];
    reg [23:0] plain_sample [0:24];
    reg [7:0] light_sample [0:24];
    reg [10:0] plain_rows [0:2][0:4], guided_rows [0:2][0:4];
    reg [10:0] row_light [0:4];
    reg [8:0] row_left [0:4], row_right [0:4];
    reg [7:0] row_min [0:4], row_max [0:4];

    generate
        for (y=0; y<5; y=y+1) begin : row
            for (x=0; x<5; x=x+1) begin : col
                localparam integer I = y*5+x;
                wire [23:0] rgb = aligned_taps[I*24 +: 24];
                wire [2:0] inside_range;
                for (c=0; c<3; c=c+1) begin : channel
                    wire [8:0] value = {1'b0,rgb[c*8 +: 8]};
                    assign inside_range[c] = value >= bounds_low[c] && value <= bounds_high[c];
                end
                wire [9:0] luma_scaled = {2'b0,rgb[23:16]} + {1'b0,rgb[15:8],1'b0}
                                       + {2'b0,rgb[7:0]} + 10'd2;
                always @(posedge aclk)
                    if (advance) begin
                        plain_sample[I] <= rgb;
                        guide_sample[I] <= &inside_range ? rgb : fine_rgb;
                        light_sample[I] <= luma_scaled[9:2];
                    end
            end
            localparam integer I = y*5;
            for (c=0; c<3; c=c+1) begin : sum_channel
                always @(posedge aclk)
                    if (advance) begin
                        plain_rows[c][y] <= sum5(plain_sample[I][c*8 +: 8],plain_sample[I+1][c*8 +: 8],
                            plain_sample[I+2][c*8 +: 8],plain_sample[I+3][c*8 +: 8],plain_sample[I+4][c*8 +: 8]);
                        guided_rows[c][y] <= sum5(guide_sample[I][c*8 +: 8],guide_sample[I+1][c*8 +: 8],
                            guide_sample[I+2][c*8 +: 8],guide_sample[I+3][c*8 +: 8],guide_sample[I+4][c*8 +: 8]);
                    end
            end
            always @(posedge aclk)
                if (advance) begin
                    row_min[y] <= min5(light_sample[I],light_sample[I+1],light_sample[I+2],light_sample[I+3],light_sample[I+4]);
                    row_max[y] <= max5(light_sample[I],light_sample[I+1],light_sample[I+2],light_sample[I+3],light_sample[I+4]);
                    row_light[y] <= sum5(light_sample[I],light_sample[I+1],light_sample[I+2],light_sample[I+3],light_sample[I+4]);
                    row_left[y] <= {1'b0,light_sample[I]} + {1'b0,light_sample[I+1]};
                    row_right[y] <= {1'b0,light_sample[I+3]} + {1'b0,light_sample[I+4]};
                end
        end
        for (c=0; c<3; c=c+1) begin : means
            reg [12:0] plain_total, guided_total;
            always @(posedge aclk)
                if (advance) begin
                    plain_total <= sum_rows(plain_rows[c][0],plain_rows[c][1],plain_rows[c][2],
                                            plain_rows[c][3],plain_rows[c][4]);
                    guided_total <= sum_rows(guided_rows[c][0],guided_rows[c][1],guided_rows[c][2],
                                             guided_rows[c][3],guided_rows[c][4]);
                    mean_rgb[c*8 +: 8] <= mean25(plain_total);
                    guided_rgb[c*8 +: 8] <= mean25(guided_total);
                end
        end
    endgenerate
    reg [7:0] min_light, max_light;
    reg [11:0] left_light, right_light, top_light, bottom_light;
    always @(posedge aclk)
        if (advance) begin
            min_light <= min5(row_min[0],row_min[1],row_min[2],row_min[3],row_min[4]);
            max_light <= max5(row_max[0],row_max[1],row_max[2],row_max[3],row_max[4]);
            left_light <= {3'b0,row_left[0]} + {3'b0,row_left[1]} + {3'b0,row_left[2]} +
                          {3'b0,row_left[3]} + {3'b0,row_left[4]};
            right_light <= {3'b0,row_right[0]} + {3'b0,row_right[1]} + {3'b0,row_right[2]} +
                           {3'b0,row_right[3]} + {3'b0,row_right[4]};
            top_light <= {1'b0,row_light[0]} + {1'b0,row_light[1]};
            bottom_light <= {1'b0,row_light[3]} + {1'b0,row_light[4]};
            span_luma <= max_light - min_light;
            horizontal_delta <= $signed({1'b0,right_light}) - $signed({1'b0,left_light});
            vertical_delta <= $signed({1'b0,bottom_light}) - $signed({1'b0,top_light});
        end
endmodule
