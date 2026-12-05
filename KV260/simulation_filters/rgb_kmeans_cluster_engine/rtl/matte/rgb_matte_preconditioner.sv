// Edge-conditioned matte style transfer for an already balanced RGB stream.
// Skin bins select one of six programmed colours; other bins emit a graded
// search colour for the downstream 30-lane classifier to quantize.
module rgb_matte_preconditioner #(
    parameter int FRAME_WIDTH = 2048,
    parameter int FRAME_HEIGHT = 1152,
    parameter CLASS_MAP_FILE = "matte_class_map.hex",
    parameter PALETTE_FILE = "matte_palette.hex"
)(
    input  logic clk, rst_n,
    input  logic s_valid, s_sof, s_eol, s_eof,
    input  logic [7:0] s_r, s_g, s_b,
    input  logic cfg_eye_enable,
    input  logic [63:0] cfg_eye0_box, cfg_eye1_box, cfg_eye2_box, cfg_eye3_box,
    output logic m_valid, m_sof, m_eol, m_eof,
    output logic [7:0] m_r, m_g, m_b
);
    logic [23:0] rgb[0:2];
    logic [2:0] v, sof, eol;
    assign rgb[0] = {s_r,s_g,s_b};
    assign {v[0],sof[0],eol[0]} = {s_valid,s_sof,s_eol};

    // Cascading two gated crosses gives an effective 5x5 support. Each
    // pass replicates borders and limits the influence of a colour edge.
    for (genvar i=0; i<2; i++) begin : surface_pass
        rgb_matte_surface_pass #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT)) smooth (
            .clk, .rst_n, .s_valid(v[i]), .s_sof(sof[i]), .s_eol(eol[i]),
            .s_rgb(rgb[i]), .m_valid(v[i+1]), .m_sof(sof[i+1]),
            .m_eol(eol[i+1]), .m_rgb(rgb[i+1])
        );
    end

    wire [7:0] red = rgb[2][23:16], green = rgb[2][15:8], blue = rgb[2][7:0];
    wire [9:0] weighted_y = {2'b0,red} + {1'b0,green,1'b0} + {2'b0,blue};
    // Clamp to [0,63] before dividing by two to obtain saturated 5-bit bins.
    function automatic logic [4:0] chroma_bin(input logic [7:0] a, b, input logic [5:0] bias);
        logic signed [9:0] delta;
        delta = $signed({2'b00,a}) - $signed({2'b00,b}) + $signed({4'b0000,bias});
        if (delta < 0) return 0;
        if (delta >= 63) return 31;
        return delta[5:1];
    endfunction
    wire [14:0] address = {weighted_y[9:5],chroma_bin(red,green,6'd8),chroma_bin(green,blue,6'd12)};
    logic [15:0] class_map [0:32767];
    logic [23:0] palette [0:29];
    initial begin
        $readmemh(CLASS_MAP_FILE, class_map);
        $readmemh(PALETTE_FILE, palette);
    end

    // Boxes describe visible scleral lobes in the incoming raster. Capture the
    // external settings once per frame. The line windows may still be emitting
    // the preceding frame when the next input SOF arrives.
    localparam int XW = $clog2(FRAME_WIDTH+2);
    localparam int YW = $clog2(FRAME_HEIGHT+2);
    // At supported video sizes the two windows delay SOF by less than one frame.
    // Extra entries for very small diagnostic rasters cover the fixed pipe delay.
    localparam int TAG_AW = (FRAME_HEIGHT >= 8 && FRAME_WIDTH >= 16) ? 1 : 5;
    logic [256:0] frame_boxes[1<<TAG_AW];
    logic [TAG_AW-1:0] head, tail;
    always_ff @(posedge clk) begin
        if (s_valid && s_sof)
            frame_boxes[tail] <= {cfg_eye_enable,cfg_eye3_box,cfg_eye2_box,cfg_eye1_box,cfg_eye0_box};
    end
    // Keep head on this frame's entry until its last centre pixel. This also
    // makes the correct metadata available on the first centre pixel itself.
    logic [XW-1:0] col;
    logic [YW-1:0] row;
    wire [256:0] boxes = frame_boxes[head];
    // A box encloses one visible lobe, with sloped upper/lower limits
    // clipped to its edges. The tapered transition zone softens the rim.
    typedef logic signed [18:0] coord_t;
    function automatic coord_t smaller(input coord_t a,b);
        return a < b ? a : b;
    endfunction
    localparam int unsigned RIM_ONE = (FRAME_WIDTH+480)/960 > 0 ? (FRAME_WIDTH+480)/960 : 1;
    localparam int unsigned RIM_THREE = (3*FRAME_WIDTH+480)/960 > 0 ? (3*FRAME_WIDTH+480)/960 : 1;
    logic [2:0] lobe_depth[4];
    for (genvar i=0; i<4; i++) begin : eye_region
        wire [63:0] box=boxes[64*i+:64];
        wire coord_t x0=coord_t'({1'b0,box[63:48]}), y0=coord_t'({1'b0,box[47:32]});
        wire coord_t x1=coord_t'({1'b0,box[31:16]}), y1=coord_t'({1'b0,box[15:0]});
        wire coord_t x=coord_t'({1'b0,col}), y=coord_t'({1'b0,row});
        wire coord_t skew=(x-((x0+x1) >>> 1)) >>> 2;
        coord_t dx,dy,corner_cut;
        always_ff @(posedge clk) begin
            dx <= smaller(x-x0,x1-1-x);
            dy <= smaller(smaller(y-y0,y1-1-y),smaller(y-y0-skew,y1-1+skew-y));
            corner_cut <= smaller(x1-x0,y1-y0) >>> 2;
        end
        wire coord_t depth=smaller(smaller(dx,dy),dx+dy-corner_cut);
        // One-hot thresholds combine overlapping lobes by maximum depth.
        assign lobe_depth[i]={depth>=coord_t'(RIM_THREE),depth>=coord_t'(RIM_ONE),depth>=0};
    end
    wire [2:0] eye_depth = lobe_depth[0] | lobe_depth[1] | lobe_depth[2] | lobe_depth[3];
    function automatic logic [7:0] channel_diff(input logic [7:0] a,b);
        return (a>b) ? a-b : b-a;
    endfunction
    wire [7:0] eye_y = weighted_y[9:2];
    wire signed [9:0] rg=$signed({2'b00,red})-$signed({2'b00,green});
    wire signed [9:0] rb=$signed({2'b00,red})-$signed({2'b00,blue});
    logic candidate;
    logic [2:0] shade;
    logic [15:0] entry;
    always_ff @(posedge clk) begin
        candidate <= boxes[256] && eye_y>=43 && eye_y<=91 &&
                     channel_diff(red,green)<=19 && channel_diff(green,blue)<=9 && rb<=24;
        // Neutral highlights get one extra level. Warm pixels get one less.
        shade <= 3'd1 + 3'(eye_y>=48) + 3'(eye_y>=53) +
                  3'(eye_y>=54 && rg<=3 && channel_diff(green,blue)<=3) - 3'(rg>=14);
        if (v[2]) entry <= class_map[address];
    end
    wire [4:0] r5=entry[14:10],g5=entry[9:5],b5=entry[4:0];
    logic [23:0] base_rgb,eye_rgb;
    logic inside_eye;
    logic [2:0] tone;
    always_comb begin
        if (shade <= (3'(!eye_depth[2])+3'(!eye_depth[1]))) tone=0;
        else tone=shade-3'(!eye_depth[2])-3'(!eye_depth[1]);
    end
    always_ff @(posedge clk) begin
        if (entry[15]) base_rgb <= palette[{2'b00,entry[2:0]} - 5'd1];
        else base_rgb <= {r5,r5[4:2],g5,g5[4:2],b5,b5[4:2]};
        inside_eye <= candidate && eye_depth[0];
        // Zero-based ROM entries for neutral shadow to soft scleral highlight.
        case (tone)
            0: eye_rgb <= palette[11];
            1: eye_rgb <= palette[12];
            2: eye_rgb <= palette[14];
            3: eye_rgb <= palette[15];
            default: eye_rgb <= palette[16];
        endcase
    end
    function automatic logic [9:0] channel_sum(input logic [23:0] rgb);
        return {2'b0,rgb[23:16]} + {2'b0,rgb[15:8]} + {2'b0,rgb[7:0]};
    endfunction
    always_ff @(posedge clk)
        {m_r,m_g,m_b} <= inside_eye && channel_sum(eye_rgb)>=channel_sum(base_rgb)+10'd32 ? eye_rgb : base_rgb;

    wire end_frame = eol[2] && row == YW'(FRAME_HEIGHT-1);
    logic [3:0] tags, tags_q;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row <= '0;
            col <= '0;
            head <= '0;
            tail <= '0;
            tags <= '0;
            tags_q <= '0;
            {m_valid,m_sof,m_eol,m_eof} <= '0;
        end else begin
            if (s_valid && s_sof) tail <= tail + 1'b1;
            if (v[2] && end_frame) head <= head + 1'b1;
            if (v[2]) col <= eol[2] ? '0 : col + 1'b1;
            if (v[2] && eol[2]) row <= end_frame ? '0 : row + 1'b1;
            tags <= {v[2],sof[2],eol[2],end_frame};
            tags_q <= tags;
            {m_valid,m_sof,m_eol,m_eof} <= tags_q;
        end
    end
endmodule

module rgb_matte_surface_pass #(
    parameter int FRAME_WIDTH = 2048,
    parameter int FRAME_HEIGHT = 1152
)(
    input logic clk, rst_n, s_valid, s_sof, s_eol,
    input logic [23:0] s_rgb,
    output logic m_valid, m_sof, m_eol,
    output logic [23:0] m_rgb
);
    localparam int XW = $clog2(FRAME_WIDTH+2);
    localparam int YW = $clog2(FRAME_HEIGHT+2);
    logic w_valid, w_sof, w_eol;
    logic [23:0] window[9];
    rgb_window3x3 #(.MAX_W(FRAME_WIDTH), .XW(XW), .YW(YW)) win (
        .clk, .rst_n, .cfg_width(XW'(FRAME_WIDTH)), .cfg_height(YW'(FRAME_HEIGHT)),
        .s_valid, .s_sof, .s_eol, .s_r(s_rgb[23:16]), .s_g(s_rgb[15:8]), .s_b(s_rgb[7:0]),
        .m_valid(w_valid), .m_sof(w_sof), .m_eol(w_eol), .sts_overrun(), .w(window)
    );

    function automatic logic [7:0] abs_diff(input logic [7:0] a,b);
        return (a >= b) ? a-b : b-a;
    endfunction
    function automatic logic [23:0] accepted(input logic [23:0] centre, neighbour);
        if (abs_diff(centre[23:16],neighbour[23:16]) <= 16 &&
            abs_diff(centre[15:8],neighbour[15:8]) <= 16 &&
            abs_diff(centre[7:0],neighbour[7:0]) <= 16)
            return neighbour;
        return centre;
    endfunction

    logic [23:0] ctr, north, south, west, east;
    always_ff @(posedge clk) begin
        ctr <= window[4];
        north <= accepted(window[4],window[1]);
        south <= accepted(window[4],window[7]);
        west <= accepted(window[4],window[3]);
        east <= accepted(window[4],window[5]);
    end
    for (genvar c=0; c<3; c++) begin : channel_mean
        wire [10:0] total = {1'b0,ctr[8*c+:8],2'b0} + {3'b0,north[8*c+:8]} +
                            {3'b0,south[8*c+:8]} + {3'b0,west[8*c+:8]} +
                            {3'b0,east[8*c+:8]} + 11'd4;
        always_ff @(posedge clk) m_rgb[8*c+:8] <= total[10:3];
    end
    logic [2:0] tags;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tags <= '0;
            {m_valid,m_sof,m_eol} <= '0;
        end else begin
            tags <= {w_valid,w_sof,w_eol};
            {m_valid,m_sof,m_eol} <= tags;
        end
    end
endmodule
