// Chart quantizer. RGB is packed as {red,green,blue}, 8 bits each.
// Three clock-enabled stages quantize the normalized chart RGB.
module matte_chart #(parameter bit MATCH_PREVIEW_RGB = 1'b1, parameter bit NEUTRAL_ENDPOINTS = 1'b1) (
    input  wire        aclk,
    input  wire        advance,
    input  wire [23:0] rgb,
    output wire [23:0] color
);
    wire [7:0] r = rgb[23:16], g = rgb[15:8], b = rgb[7:0];
    wire [7:0] lo_rg = r < g ? r : g;
    wire [7:0] hi_rg = r > g ? r : g;
    wire [9:0] luma4 = {2'b0,r} + {1'b0,g,1'b0} + {2'b0,b};

    // The nine brightness bands bound the chroma in shadows and highlights.
    reg [7:0] tone;
    reg [6:0] chroma_limit;
    always @* begin
        if      (luma4 < 10'd34)  begin tone = 8'd40;  chroma_limit = 7'd0;  end
        else if (luma4 < 10'd170) begin tone = 8'd64;  chroma_limit = 7'd32; end
        else if (luma4 < 10'd306) begin tone = 8'd88;  chroma_limit = 7'd48; end
        else if (luma4 < 10'd442) begin tone = 8'd112; chroma_limit = 7'd64; end
        else if (luma4 < 10'd578) begin tone = 8'd136; chroma_limit = 7'd64; end
        else if (luma4 < 10'd714) begin tone = 8'd160; chroma_limit = 7'd64; end
        else if (luma4 < 10'd850) begin tone = 8'd184; chroma_limit = 7'd48; end
        else if (luma4 < 10'd986) begin tone = 8'd208; chroma_limit = 7'd32; end
        else                      begin tone = 8'd232; chroma_limit = 7'd0;  end
    end

    // Stage 1. Register the extrema and the luma-dependent grade.
    reg [23:0] rgb1;
    reg near_black1, near_white1;
    reg [2:0] rising1, rising2;
    reg [7:0] lo1, hi1, tone1;
    reg [6:0] limit1;
    always @(posedge aclk)
        if (advance) begin
            rgb1  <= rgb;
            // Sorted hue progresses R->G, G->B and B->R in rising sectors.
            // At exactly 15 degrees from a bin center, advance toward the
            // next hue bin; this chooses the lower channel on falling sectors.
            rising1 <= {(b>=r && b>=g),(r>=g && r>=b),(g>=r && g>=b)};
            lo1   <= lo_rg < b ? lo_rg : b;
            hi1   <= hi_rg > b ? hi_rg : b;
            tone1 <= tone;
            near_black1 <= luma4 <= 10'd40;
            near_white1 <= luma4 >= 10'd980;
            limit1 <= chroma_limit;
        end

    // Stage 2. Each channel's position within [min,max] determines its hue.
    wire [7:0] span = hi1 - lo1;
    wire [6:0] raw_chroma = span < 8'd32  ? 7'd0  :
                            span < 8'd96  ? 7'd16 :
                            span < 8'd160 ? 7'd32 :
                            span < 8'd224 ? 7'd48 : 7'd64;
    reg [7:0] span2, tone2;
    reg [9:0] triple_span2;
    reg [6:0] chroma2;
    wire [23:0] delta2;
    genvar c;
    generate
        for (c = 0; c < 3; c = c + 1) begin : channel_delta
            reg [7:0] delta;
            always @(posedge aclk)
                if (advance) delta <= rgb1[c*8 +: 8] - lo1;
            assign delta2[c*8 +: 8] = delta;
        end
    endgenerate
    always @(posedge aclk)
        if (advance) begin
            rising2 <= rising1;
            span2 <= span;
            triple_span2 <= {2'b0,span} + {1'b0,span,1'b0};
            // Near-neutral JPEG plateaus reach the end bands slightly sooner.
            // For max-min <= 2, use Y <= 10 or Y >= 245 as the endpoints.
            if (NEUTRAL_ENDPOINTS && span <= 8'd2 && near_black1)
                tone2 <= 8'd40;
            else if (NEUTRAL_ENDPOINTS && span <= 8'd2 && near_white1)
                tone2 <= 8'd232;
            else
                tone2 <= tone1;
            chroma2 <= raw_chroma < limit1 ? raw_chroma : limit1;
        end

    // Stage 3. Quantize a hue sector to zero, half, or full band chroma.
    wire [20:0] levels3;
    generate
        for (c = 0; c < 3; c = c + 1) begin : sector
            wire [9:0] delta4 = {delta2[c*8 +: 8],2'b0};
            reg [6:0] level;
            always @(posedge aclk)
                if (advance) begin
                    if (delta4 < {2'b0,span2} || (delta4 == {2'b0,span2} && !rising2[c]))
                        level <= 7'd0;
                    else if (delta4 < triple_span2 || (delta4 == triple_span2 && !rising2[c]))
                        level <= chroma2 >> 1;
                    else
                        level <= chroma2;
                end
            assign levels3[c*7 +: 7] = level;
        end
    endgenerate
    reg [7:0] tone3;
    always @(posedge aclk)
        if (advance) tone3 <= tone2;

    // Keep the weighted luma at the selected tone after adding band chroma.
    wire [6:0] dr = levels3[20:14], dg = levels3[13:7], db = levels3[6:0];
    wire [8:0] offset4 = {2'b0,dr} + {1'b0,dg,1'b0} + {2'b0,db};
    wire [7:0] base = tone3 - {1'b0,offset4[8:2]};
    wire [23:0] native_color = {base + {1'b0,dr},base + {1'b0,dg},base + {1'b0,db}};

    // A common base offset moves JPEG Y by the same amount and leaves Cb/Cr
    // unchanged. Thus the decoder rounding correction depends only on the
    // RGB chroma triple, which has 49 possibilities. These signed two-bit
    // deltas equal a full JPEG color conversion on all chart palette entries.
    generate if (MATCH_PREVIEW_RGB) begin : preview_rgb
        reg [5:0] correction; // signed R, G, B deltas, two bits each
        always @* begin
            case ({dr[6:3],dg[6:3],db[6:3]})
                12'h048, 12'h204: correction = 6'b110011;
                12'h006, 12'h020, 12'h220, 12'h404: correction = 6'b110000;
                12'h808: correction = 6'b001111;
                12'h021, 12'h084, 12'h102, 12'h210, 12'h402, 12'h440: correction = 6'b001100;
                12'h044, 12'h480: correction = 6'b000011;
                12'h400, 12'h408: correction = 6'b000001;
                12'h004, 12'h012, 12'h042, 12'h120, 12'h201, 12'h804: correction = 6'b000100;
                12'h080: correction = 6'b000101;
                12'h002, 12'h040, 12'h202, 12'h660: correction = 6'b010000;
                12'h240, 12'h840: correction = 6'b010001;
                default: correction = 6'b0;
            endcase
        end
        for (c=0; c<3; c=c+1) begin : channel
            wire [1:0] adjust_by = correction[2*c +:2];
            assign color[8*c +:8] = native_color[8*c +:8] + {{6{adjust_by[1]}},adjust_by};
        end
    end else begin : native_rgb
        assign color = native_color;
    end endgenerate
endmodule
