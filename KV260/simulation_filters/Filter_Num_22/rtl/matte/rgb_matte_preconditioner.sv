// Edge-conditioned matte style transfer for an already balanced RGB stream.
// Skin bins select one of six programmed colours; other bins emit a graded
// search colour for the downstream 30-lane classifier to quantize.
module rgb_matte_preconditioner #(
    parameter int FRAME_WIDTH = 2048,
    parameter int FRAME_HEIGHT = 1152,
    parameter CLASS_MAP_FILE = "matte_class_map.hex",
    parameter PALETTE_FILE = "matte_palette.hex",
    parameter int SURFACE_GRADE = 0
)(
    input  logic clk, rst_n,
    input  logic s_valid, s_sof, s_eol, s_eof,
    input  logic [7:0] s_r, s_g, s_b,
    input  logic cfg_eye_enable,
    input  logic [63:0] cfg_eye0_box, cfg_eye1_box, cfg_eye2_box, cfg_eye3_box,
    output logic m_valid, m_sof, m_eol, m_eof,
    output logic [7:0] m_r, m_g, m_b,
    input logic [3:0] cfg_eye_curve_mask, cfg_eye_curve_cap,
    input logic [159:0] cfg_eye0_curve, cfg_eye1_curve, cfg_eye2_curve, cfg_eye3_curve,
    input logic cfg_eye_glint_enable,
    input logic [3:0] cfg_eye_warm_mask
);
    logic [23:0] rgb[0:2];
    logic [2:0] v, sof, eol;
    logic [1:0] local_peak;
    assign rgb[0] = {s_r,s_g,s_b};
    assign {v[0],sof[0],eol[0]} = {s_valid,s_sof,s_eol};

    // Cascading two gated crosses gives an effective 5x5 support. Each
    // pass replicates borders and limits the influence of a colour edge.
    for (genvar i=0; i<2; i++) begin : surface_pass
        rgb_matte_surface_pass #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT)) smooth (
            .clk, .rst_n, .s_valid(v[i]), .s_sof(sof[i]), .s_eol(eol[i]),
            .s_rgb(rgb[i]), .m_valid(v[i+1]), .m_sof(sof[i+1]),
            .m_eol(eol[i+1]), .m_rgb(rgb[i+1]), .m_peak(local_peak[i])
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
    logic [257:0] frame_boxes[1<<TAG_AW];
    // Curves and boxes use the same input-SOF write and output-frame read tags.
    logic [651:0] frame_curves[1<<TAG_AW];
    logic [TAG_AW-1:0] head, tail;
    always_ff @(posedge clk) begin
        if (s_valid && s_sof) begin
            frame_curves[tail] <= {cfg_eye_warm_mask,cfg_eye_curve_mask,cfg_eye_curve_cap,cfg_eye3_curve,cfg_eye2_curve,
                                   cfg_eye1_curve,cfg_eye0_curve};
            frame_boxes[tail] <= {cfg_eye_glint_enable,cfg_eye_enable,cfg_eye3_box,cfg_eye2_box,cfg_eye1_box,cfg_eye0_box};
        end
    end
    // Keep head on this frame's entry until its last centre pixel. This also
    // makes the correct metadata available on the first centre pixel itself.
    logic [XW-1:0] col;
    logic [YW-1:0] row;
    wire [257:0] boxes = frame_boxes[head];
    wire [651:0] curves = frame_curves[head];
    // A box encloses one visible lobe, with sloped upper/lower limits
    // clipped to its edges. The tapered transition zone softens the rim.
    typedef logic signed [18:0] coord_t;
    function automatic coord_t smaller(input coord_t a,b);
        return a < b ? a : b;
    endfunction
    localparam int unsigned RIM_ONE = (FRAME_WIDTH+480)/960 > 0 ? (FRAME_WIDTH+480)/960 : 1;
    localparam int unsigned RIM_THREE = (3*FRAME_WIDTH+480)/960 > 0 ? (3*FRAME_WIDTH+480)/960 : 1;
    logic [2:0] lobe_depth[4];
    logic [3:0] iris_box, eye_surround;
    for (genvar i=0; i<4; i++) begin : eye_region
        wire [63:0] box=boxes[64*i+:64];
        wire coord_t x0=coord_t'({1'b0,box[63:48]}), y0=coord_t'({1'b0,box[47:32]});
        wire coord_t x1=coord_t'({1'b0,box[31:16]}), y1=coord_t'({1'b0,box[15:0]});
        wire coord_t x=coord_t'({1'b0,col}), y=coord_t'({1'b0,row});
        assign eye_surround[i]=x1>x0 && y1>y0 &&
            x>=x0-((x1-x0)>>>1) && x<x1+((x1-x0)>>>1) &&
            y>=y0-((y1-y0)>>>1) && y<y1+((y1-y0)>>>1);
        assign iris_box[i]=(x>=x0 && x<x1 && y>=y0 && y<y1);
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
    wire [2:0] box_depth = lobe_depth[0] | lobe_depth[1] | lobe_depth[2] | lobe_depth[3];
    function automatic logic [7:0] channel_diff(input logic [7:0] a,b);
        return (a>b) ? a-b : b-a;
    endfunction
    wire [7:0] eye_y = weighted_y[9:2];
    // Use only a measured local peak within a supplied iris search region.
    // The small valid-pixel history scales with the active raster. Mask the
    // first 7*spacing samples of every row so old rows cannot influence it.
    localparam int SPACING=(FRAME_WIDTH+480)/960 > 0 ? (FRAME_WIDTH+480)/960 : 1;
    logic [7:0] prev_y[1:7*SPACING];
    always_ff @(posedge clk) begin
        if (v[2]) begin
            prev_y[1]<=eye_y;
            for (int i=2;i<=7*SPACING;i++) prev_y[i]<=prev_y[i-1];
        end
    end
    wire [9:0] back_sum={2'b0,prev_y[4*SPACING]} + {2'b0,prev_y[5*SPACING]} +
                        {2'b0,prev_y[6*SPACING]} + {2'b0,prev_y[7*SPACING]};
    wire signed [9:0] glint_contrast=$signed({2'b0,eye_y})-$signed({2'b0,back_sum[9:2]});
    wire measured_peak=boxes[257] && boxes[256] && (|curves[647:644]) &&
                       (|iris_box) && local_peak[1] && 32'(col)>=7*SPACING &&
                       32'(col)<FRAME_WIDTH-1 && row>0 && 32'(row)<FRAME_HEIGHT-1 &&
                       eye_y>=36 && eye_y<=74 && channel_diff(red,green)<=4 &&
                       channel_diff(green,blue)<=4 && channel_diff(red,blue)<=4;
    logic [1:0] peak1,peak2,peak3;
    always_ff @(posedge clk) begin
        if (!measured_peak || glint_contrast<9) peak1<=0;
        else if (glint_contrast<10) peak1<=1;
        else if (glint_contrast<12) peak1<=2;
        else peak1<=3;
        peak2<=peak1; peak3<=peak2;
    end
    wire signed [9:0] rg=$signed({2'b00,red})-$signed({2'b00,green});
    wire signed [9:0] rb=$signed({2'b00,red})-$signed({2'b00,blue});
    // Geometry and colour decisions meet at stage 3. Select the deepest
    // enabled curve tier; the lowest descriptor index wins ties.
    logic [2:0] curve_depth[4];
    logic [3:0] lower_third;
    wire wide_lid;
    if (SURFACE_GRADE < 2) assign wide_lid=1'b0;
    wire [1:0] shading_band[4];
    wire [19:0] lobe_offsets[4];
    for (genvar i=0; i<4; i++) begin : curved_region
        rgb_eye_lobe_curve #(.RIM_ONE(RIM_ONE),.RIM_THREE(RIM_THREE)) aperture (
            .clk, .x(16'(col)), .y(16'(row)), .descriptor(curves[i*160+:160]),
            .depth(curve_depth[i]), .lower_third(lower_third[i]), .shading_band(shading_band[i]), .offsets(lobe_offsets[i]), .wide_lid
        );
    end
    logic [11:0] flags1,flags2,flags3;
    logic [2:0] warm_chroma;
    logic [2:0] box_depth2,box_depth3;
    logic [3:0] shade1,shade2,shade3;
    logic candidate1,candidate2,candidate3;
    logic [15:0] entry1,entry2,entry;
    // Align the spatial search colour with its three-stage class ROM lookup.
    logic [23:0] spatial1, spatial2, spatial3;
    always_ff @(posedge clk) begin
        warm_chroma<={warm_chroma[1:0],rg>=12};
        flags1<=curves[651:640]; flags2<=flags1; flags3<=flags2;
        box_depth2<=box_depth; box_depth3<=box_depth2;
        if (|curves[647:644]) begin
            candidate1<=boxes[256] && eye_y>=34 && eye_y<=95 && channel_diff(red,green)<=32 &&
                        channel_diff(green,blue)<=18 && rb<=44;
            shade1<=4'd2 + 4'(eye_y>=43) + 4'(eye_y>=54) + 4'(eye_y>=62) - 4'(rg>=17);
        end else begin
            candidate1<=boxes[256] && eye_y>=43 && eye_y<=91 && channel_diff(red,green)<=19 &&
                        channel_diff(green,blue)<=9 && rb<=24;
            shade1<=4'd1 + 4'(eye_y>=48) + 4'(eye_y>=53) +
                    4'(eye_y>=54 && rg<=3 && channel_diff(green,blue)<=3) - 4'(rg>=14);
        end
        candidate2<=candidate1; candidate3<=candidate2;
        shade2<=shade1; shade3<=shade2;
        if (v[2]) entry1<=class_map[address];
        entry2<=entry1; entry<=entry2;
        spatial1<=rgb[2]; spatial2<=spatial1; spatial3<=spatial2;
    end
    logic [2:0] eye_depth;
    logic cap,warm_lobe,on_lower_lid;
    always_comb begin
        eye_depth=box_depth3;
        cap=0; warm_lobe=0; on_lower_lid=0;
        if (|flags3[7:4]) begin
            eye_depth=0;
            for (int i=0;i<4;i++) begin
                if (flags3[4+i] && curve_depth[i]>eye_depth) begin
                    eye_depth=curve_depth[i];
                    cap=flags3[i];
                    warm_lobe=flags3[8+i];
                    on_lower_lid=lower_third[i];
                end
            end
        end
    end
    wire [3:0] reduction=4'(!eye_depth[2])+4'(!eye_depth[1])+4'(cap);
    wire [3:0] tone=shade3<=reduction ? 4'd0 : shade3-reduction;
    wire [4:0] r5=entry[14:10],g5=entry[9:5],b5=entry[4:0];
    logic [23:0] base_rgb,eye_rgb;
    logic [4:0] surface_slot;
    logic [2:0] protect_eye;
    if (SURFACE_GRADE == 1) begin : surface_grade
        rgb_surface_palette_index #(.WIDTH(FRAME_WIDTH),.XW(XW)) spatial_index (
            .clk, .valid(v[2]), .first_row(row==0), .x(col), .rgb(rgb[2]), .luma(eye_y), .slot(surface_slot));
    end else assign surface_slot=0;
    if (SURFACE_GRADE != 0) begin
        always_ff @(posedge clk) protect_eye<={protect_eye[1:0],boxes[256] && (|eye_surround)};
    end else begin
        assign protect_eye=0;
    end
    logic inside_eye,inside_glint;
    always_ff @(posedge clk) begin
        if (surface_slot!=0 && !protect_eye[2] && !(candidate3 && eye_depth[0]))
            base_rgb <= palette[surface_slot-1'b1];
        else if (entry == 16'h8000) base_rgb <= spatial3;
        else if (entry[15]) base_rgb <= palette[{2'b00,entry[2:0]} - 5'd1];
        else base_rgb <= {r5,r5[4:2],g5,g5[4:2],b5,b5[4:2]};
        inside_eye <= candidate3 && eye_depth[0];
        inside_glint <= peak3!=0 && !eye_depth[0];
        // The scleral aperture takes priority over an overlapping iris box.
        if (peak3!=0 && !eye_depth[0]) begin
            case (peak3)
                1: eye_rgb<=palette[11];
                2: eye_rgb<=palette[12];
                default: eye_rgb<=palette[14];
            endcase
        end else if (warm_lobe && on_lower_lid && !eye_depth[2] && warm_chroma[2]) begin
            // Slightly warm source pixels near the lower lid retain a warm rim.
            case (tone)
                0: eye_rgb <= palette[24];
                1: eye_rgb <= palette[25];
                default: eye_rgb <= palette[26];
            endcase
        end else begin
            case (tone)
                0: eye_rgb <= palette[11];
                1: eye_rgb <= palette[12];
                2: eye_rgb <= palette[14];
                3: eye_rgb <= palette[15];
                // Restrain the brightest scleral tone in the upper lid's shadow.
                default: eye_rgb <= warm_lobe && !on_lower_lid ? palette[15] : palette[16];
            endcase
        end
    end
    function automatic logic [9:0] channel_sum(input logic [23:0] rgb);
        return {2'b0,rgb[23:16]} + {2'b0,rgb[15:8]} + {2'b0,rgb[7:0]};
    endfunction
    logic [23:0] matte_rgb;
    logic [3:0] matte_tags;
    wire dark_glint = inside_glint && base_rgb[23:16]<=66 && base_rgb[15:8]<=66 && base_rgb[7:0]<=66;
    always_ff @(posedge clk)
        matte_rgb <= (inside_eye || dark_glint) && channel_sum(eye_rgb)>=channel_sum(base_rgb)+10'd32 ? eye_rgb : base_rgb;

    wire end_frame = eol[2] && row == YW'(FRAME_HEIGHT-1);
    logic [3:0] tags, tags2, tags3, tags_q;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row <= '0;
            col <= '0;
            head <= '0;
            tail <= '0;
            tags <= '0;
            tags2 <= '0; tags3 <= '0; tags_q <= '0;
            matte_tags <= '0;
        end else begin
            if (s_valid && s_sof) tail <= tail + 1'b1;
            if (v[2] && end_frame) head <= head + 1'b1;
            if (v[2]) col <= eol[2] ? '0 : col + 1'b1;
            if (v[2] && eol[2]) row <= end_frame ? '0 : row + 1'b1;
            tags <= {v[2],sof[2],eol[2],end_frame};
            tags2 <= tags; tags3 <= tags2; tags_q <= tags3;
            matte_tags <= tags_q;
        end
    end
    if (SURFACE_GRADE >= 2) begin : surface_bands
        localparam int ALIGN = (SURFACE_GRADE == 3 ? 20 : 15) - 5;
        logic [4:0] band_slot;
        // The surface tree consumes its features at v[2], before the three
        // registered aperture-depth stages. Use the same frame tag as col/row.
        wire [3:0] near_eye, near_lower_lid;
        for (genvar i=0; i<4; i++) begin : shading_region
            assign near_eye[i] = curves[644+i] && shading_band[i] != 0;
            assign near_lower_lid[i] = curves[644+i] && shading_band[i] == 2;
        end
        wire [1:0] eye_band = !boxes[256] ? 2'd0 :
                              (|near_lower_lid) ? 2'd2 : {1'b0, |near_eye};
        wire eye_entry_enabled;
        // Use the lowest numbered lobe at the winning band priority.
        logic [19:0] eye_offsets;
        always_comb begin
            eye_offsets = '0;
            for (int i=3; i>=0; i--)
                if (near_eye[i] && shading_band[i]==eye_band)
                    eye_offsets = lobe_offsets[i];
        end
        rgb_surface_bands #(.WIDTH(FRAME_WIDTH),.XW(XW),.DETAIL(SURFACE_GRADE==3)) lookup (
            .clk,.valid(v[2]),.first_row(row==0),.x(col),.rgb(rgb[2]),.luma(eye_y),.eye_band,.eye_offsets,.wide_lid,.eye_entry_enabled,.slot(band_slot));
        logic [2:0] in_eye_band;
        logic preserve4, preserve5;
        always_ff @(posedge clk) begin
            in_eye_band<={in_eye_band[1:0], |eye_band};
            // At the rim the eye tree may choose a surface color. The scleral
            // core and the iris search box retain the existing eye grade.
            preserve4<=protect_eye[2] || (candidate3 && eye_depth[0] &&
                       (!eye_entry_enabled || !in_eye_band[2] || eye_depth[2]));
            preserve5<=preserve4;
        end
        // Align the protected eye color with the selected tree depth.
        // The existing eye RGB and sidebands arrive at clock 5.
        logic [24:0] bypass[0:ALIGN];
        logic [3:0] sideband[0:ALIGN];
        assign bypass[0]={preserve5,matte_rgb};
        assign sideband[0]=matte_tags;
        for(genvar i=1;i<=ALIGN;i++) begin : align_pixel
            always_ff @(posedge clk) bypass[i]<=bypass[i-1];
            always_ff @(posedge clk or negedge rst_n)
                if(!rst_n) sideband[i]<='0; else sideband[i]<=sideband[i-1];
        end
        logic [23:0] chosen;
        logic keep_center;
        logic [3:0] chosen_tags;
        always_ff @(posedge clk) begin
            chosen<=bypass[ALIGN][24] ? bypass[ALIGN][23:0] : palette[band_slot-1'b1];
            keep_center<=bypass[ALIGN][24];
        end
        always_ff @(posedge clk or negedge rst_n)
            if(!rst_n) chosen_tags<=0; else chosen_tags<=sideband[ALIGN];
        rgb_band_median #(.WIDTH(FRAME_WIDTH),.HEIGHT(FRAME_HEIGHT)) finish_surface (
            .clk,.rst_n,.s_valid(chosen_tags[3]),.s_sof(chosen_tags[2]),.s_eol(chosen_tags[1]),
            .s_protect(keep_center),.s_rgb(chosen),.m_valid,.m_sof,.m_eol,.m_eof,
            .m_rgb({m_r,m_g,m_b}));
    end else begin
        assign {m_r,m_g,m_b}=matte_rgb;
        assign {m_valid,m_sof,m_eol,m_eof}=matte_tags;
    end
endmodule

module rgb_matte_surface_pass #(
    parameter int FRAME_WIDTH = 2048,
    parameter int FRAME_HEIGHT = 1152
)(
    input logic clk, rst_n, s_valid, s_sof, s_eol,
    input logic [23:0] s_rgb,
    output logic m_valid, m_sof, m_eol,
    output logic [23:0] m_rgb,
    output logic m_peak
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

    // Reject a single material boundary or linear ramp: the first-pass
    // centre must exceed both opposite diagonal samples on at least one axis.
    wire [7:0] nw=window[0][15:8], ne=window[2][15:8];
    wire [7:0] sw=window[6][15:8], se=window[8][15:8], cg=window[4][15:8];
    wire [9:0] diagonals={2'b0,nw}+{2'b0,ne}+{2'b0,sw}+{2'b0,se};
    logic peak_d;
    always_ff @(posedge clk) begin
        peak_d<=({1'b0,cg,2'b0} >= {1'b0,diagonals} + 11'd4) &&
                ((cg>nw && cg>se) || (cg>ne && cg>sw));
        m_peak<=peak_d;
    end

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

// Inclusive four-knot scleral aperture. Compute rounded row-interpolated
// left/right edges by cross multiplication, with four pipelined products.
module rgb_eye_lobe_curve #(
    parameter int RIM_ONE=1, RIM_THREE=3
)(
    input logic clk,
    input logic [15:0] x,y,
    input logic [159:0] descriptor,
    output logic [2:0] depth,
    output logic lower_third,
    output wire [1:0] shading_band,
    input wire wide_lid,
    output wire [19:0] offsets
);
    typedef logic signed [18:0] coord_t;
    typedef logic signed [35:0] product_t;
    wire [15:0] ymin=descriptor[159:144], ymax=descriptor[143:128];
    wire [15:0] left[4], right[4];
    logic [3:0] ordered;
    for (genvar i=0; i<4; i++) begin : knots
        assign left[i]=descriptor[127-32*i-:16];
        assign right[i]=descriptor[111-32*i-:16];
        assign ordered[i]=left[i]<=right[i];
    end
    wire coord_t yy=coord_t'({1'b0,y}), xx=coord_t'({1'b0,x});
    wire coord_t h=coord_t'({1'b0,ymax})-coord_t'({1'b0,ymin});
    wire coord_t top=yy-coord_t'({1'b0,ymin}), bottom=coord_t'({1'b0,ymax})-yy;
    wire coord_t phase=top+(top<<<1);
    wire [1:0] k=(phase>=h+h) ? 2'd2 : (phase>=h ? 2'd1 : 2'd0);
    wire coord_t f=(k==2) ? phase-h-h : (k==1 ? phase-h : phase);
    wire coord_t xl=coord_t'({1'b0,left[k]}), xr=coord_t'({1'b0,right[k]});
    wire [1:0] next_k=k+2'd1;
    logic signed [16:0] height1, frac1;
    coord_t left_dx1,right_dx1,left_slope1,right_slope1;
    logic [2:0] vertical1,vertical2,vertical3;
    logic [2:0] last_segment;
    always_ff @(posedge clk) last_segment<={last_segment[1:0],k==2};
    assign lower_third=last_segment[2];
    wire coord_t y_margin=(top<bottom)?top:bottom;
    wire valid=(ymax>ymin) && (&ordered);
    // A lobe height sets the reach across the lid. Source color and contrast
    // still choose the palette entry within each band.
    wire coord_t mid_l = coord_t'({1'b0,(left[1]<left[2] ? left[1] : left[2])});
    wire coord_t mid_r = coord_t'({1'b0,(right[1]>right[2] ? right[1] : right[2])});
    wire below_rim = bottom <= (h>>>2);
    // Widen the lower band toward the iris to include the lower-lid shadow.
    // A height is at most 65535, so 3*h fits in signed coord_t.
    wire coord_t three_quarters = (h + (h<<<1))>>>2;
    wire coord_t reach = wide_lid ? three_quarters : (h>>>1);
    wire coord_t margin = below_rim ? (wide_lid ? h : three_quarters) : (h>>>3);
    wire near_lobe = valid && xx>=mid_l-margin && xx<=mid_r+margin &&
                     top>=-(h>>>2) && bottom>=-reach;
    function automatic logic [9:0] clip_offset(input coord_t value);
        if (value < -19'sd512) return 10'h200;
        if (value > 19'sd511) return 10'h1ff;
        return value[9:0];
    endfunction
    assign offsets = {clip_offset(-bottom), clip_offset(xx-mid_l)};
    assign shading_band = !near_lobe ? 2'd0 : below_rim ? 2'd2 : 2'd1;
    always_ff @(posedge clk) begin
        height1<=h[16:0]; frac1<=f[16:0];
        left_dx1<=xx-xl+19'sd1; right_dx1<=xr-xx;
        left_slope1<=coord_t'({1'b0,left[next_k]})-xl;
        right_slope1<=coord_t'({1'b0,right[next_k]})-xr;
        vertical1<=valid ? {y_margin>=coord_t'(RIM_THREE),y_margin>=coord_t'(RIM_ONE),y_margin>=0} : 3'b0;
    end
    product_t left_base2,left_interp2,right_base2,right_interp2;
    logic signed [16:0] height2;
    always_ff @(posedge clk) begin
        left_base2<=left_dx1*height1; left_interp2<=left_slope1*frac1;
        right_base2<=right_dx1*height1; right_interp2<=right_slope1*frac1;
        height2<=height1; vertical2<=vertical1;
    end
    product_t left_room,right_room,one_limit,three_limit;
    wire product_t h2=product_t'(height2);
    always_ff @(posedge clk) begin
        // x>=round(left) iff (x+1)*H > numerator(left)+floor(H/2).
        // On the right the analogous test is x*H <= numerator(right)+floor(H/2).
        left_room<=left_base2-left_interp2-(h2>>>1)-36'sd1;
        right_room<=right_base2+right_interp2+(h2>>>1);
        one_limit<=h2*RIM_ONE; three_limit<=h2*RIM_THREE;
        vertical3<=vertical2;
    end
    assign depth=vertical3 & {left_room>=three_limit && right_room>=three_limit,
                              left_room>=one_limit && right_room>=one_limit,
                              left_room>=0 && right_room>=0};
endmodule
