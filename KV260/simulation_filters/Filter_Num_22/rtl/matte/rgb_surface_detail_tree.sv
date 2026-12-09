// Compact, level-banked palette selector. Adjacent daughter nodes form one
// address pair. A terminal word carries its palette slot to the output.
module rgb_surface_detail_tree #(parameter int WIDTH=2048, XW=$clog2(WIDTH+2)) (
    input logic clk, valid, first_row,
    input logic [XW-1:0] x,
    input logic [23:0] rgb,
    input logic [209:0] base,
    output logic [4:0] slot,
    input logic [1:0] eye_band,
    input logic [19:0] eye_offsets,
    output wire wide_lid, eye_entry_enabled
);
    localparam int DEPTH=20, ADDRESS_BITS=12, EYE_LEVEL=8, EYE_ADDRESS_BITS=8;
    wire [469:0] inputs;
    assign inputs[209:0]=base;
    for (genvar c=0; c<3; c++) begin : relative_color
        wire signed [9:0] near_color=base[10*c+:10];
        wire signed [9:0] broad_color=base[10*(9+c)+:10];
        wire signed [9:0] surround_color=base[10*(18+c)+:10];
        assign inputs[10*(21+c)+:10]=near_color-broad_color;
        assign inputs[10*(24+c)+:10]=near_color-surround_color;
        assign inputs[10*(27+c)+:10]=broad_color-surround_color;
    end
    assign inputs[300+:10]=$signed(base[10+:10])-$signed(base[20+:10]);
    assign inputs[310+:10]=$signed(base[30+:10])-$signed(base[150+:10]);

    // Keep five previous luminance values per column. Both axes replicate
    // their first sample so narrow rasters and back-to-back frames are defined.
    wire [7:0] y=8'((77*int'(rgb[23:16])+150*int'(rgb[15:8])+29*int'(rgb[7:0]))>>8);
    logic [39:0] lines[WIDTH];
    wire [39:0] history=first_row ? {5{y}} : lines[x];
    always_ff @(posedge clk) if(valid) lines[x]<={history[31:0],y};

    wire [7:0] tap[1:5][0:4];
    for(genvar r=1;r<=5;r++) begin : line_taps
        assign tap[r][0]=history[8*(r-1)+:8];
        logic [31:0] prior;
        wire [31:0] left=x==0 ? {4{tap[r][0]}} : prior;
        always_ff @(posedge clk) if(valid) prior<={left[23:0],tap[r][0]};
        for(genvar c=1;c<=4;c++)
            assign tap[r][c]=left[8*(c-1)+:8];
    end

    function automatic logic signed [9:0] difference(input logic [7:0] a,b);
        return $signed({2'b0,a})-$signed({2'b0,b});
    endfunction
    function automatic logic signed [9:0] relief(input logic [7:0] center,a,b);
        return difference(center, a>b ? a : b);
    endfunction
    function automatic logic signed [9:0] greater(input logic signed [9:0] a,b);
        return a>b ? a : b;
    endfunction
    wire [7:0] near_y=tap[3][1], center=tap[3][2];
    wire signed [9:0] ridge[4];
    assign ridge[0]=relief(center,tap[3][0],tap[3][4]);
    assign ridge[1]=relief(center,tap[1][2],tap[5][2]);
    assign ridge[2]=relief(center,tap[1][0],tap[5][4]);
    assign ridge[3]=relief(center,tap[5][0],tap[1][4]);
    assign inputs[320+:10]={2'b0,near_y};
    assign inputs[330+:10]={2'b0,tap[2][0]};
    assign inputs[340+:10]={2'b0,tap[4][0]};
    assign inputs[350+:10]={2'b0,center};
    assign inputs[360+:10]=difference(base[30+:8],near_y);
    for(genvar i=0;i<4;i++) assign inputs[370+10*i+:10]=ridge[i];
    assign inputs[410+:10]=greater(greater(ridge[0],ridge[1]),greater(ridge[2],ridge[3]));
    assign inputs[420+:10]=difference(near_y,base[60+:8]);
    assign inputs[430+:10]=difference(near_y,base[90+:8]);

    assign inputs[440+:10]={8'd0,eye_band};
    assign inputs[450+:20]=eye_offsets;

    logic [469:0] features[0:DEPTH-1];
    logic [27:0] node[0:DEPTH-1];
    // Bank 1 has only child pair 0. Its unused root pointer bit 25 enables
    // the appended eye pages. Both trees share one read port per level.
    assign eye_entry_enabled=node[0][25];
    assign wide_lid=node[0][24];
    assign features[0]=inputs;
    for (genvar k=0; k<=DEPTH; k++) begin : level
        localparam int AW = k<ADDRESS_BITS ? k : ADDRESS_BITS;
        localparam int DW = k==DEPTH ? 5 : 28;
        localparam string FILE_NAME={"surface_detail_",8'(48+k/10),8'(48+k%10),".hex"};
        localparam int EYE_AW = k<EYE_LEVEL ? 0 :
                                k-EYE_LEVEL<EYE_ADDRESS_BITS ? k-EYE_LEVEL : EYE_ADDRESS_BITS;
        localparam int BASE_WORDS = 1 << AW;
        localparam int EYE_WORDS = k<EYE_LEVEL ? 0 : (1 << EYE_AW);
        logic [DW-1:0] rom[0:BASE_WORDS+EYE_WORDS-1];
        initial $readmemh(FILE_NAME,rom);
        if (k==0) assign node[0]=rom[0];
        else begin
            wire [27:0] parent=node[k-1];
            wire [5:0] selector={parent[27],parent[14:10]};
            wire signed [9:0] pixel=features[k-1][10*selector+:10];
            wire signed [9:0] threshold=parent[9:0]^10'h200;
            wire in_eye = eye_entry_enabled && (|features[k-1][441:440]);
            wire enter_eye = (k == EYE_LEVEL) && in_eye;
            wire [AW-1:0] child = AW'({parent[25:15],pixel>threshold});
            localparam int READ_AW = $clog2(BASE_WORDS + EYE_WORDS);
            wire [READ_AW-1:0] address;
            if (k < EYE_LEVEL) assign address = child;
            else begin
                // The first eye page has one word; subsequent pointers are
                // relative to that level's page. Normal addresses stay intact.
                wire [AW-1:0] offset = child & AW'(EYE_WORDS-1);
                assign address = in_eye ? {1'b1,offset} : {1'b0,child};
            end
            if (k==DEPTH) begin
                always_ff @(posedge clk) slot<=parent[26] ? parent[4:0] : rom[address];
            end else begin
                always_ff @(posedge clk) begin
                    node[k]<=parent[26] && !enter_eye ? parent : rom[address];
                    features[k]<=features[k-1];
                end
            end
        end
    end
endmodule
