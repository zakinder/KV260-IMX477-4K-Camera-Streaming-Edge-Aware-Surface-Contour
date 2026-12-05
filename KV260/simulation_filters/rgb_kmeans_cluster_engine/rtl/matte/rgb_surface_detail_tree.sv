// Compact, level-banked palette selector. Adjacent daughter nodes form one
// address pair. A terminal word carries its palette slot to the output.
module rgb_surface_detail_tree (
    input logic clk,
    input logic [209:0] base,
    output logic [4:0] slot
);
    localparam int DEPTH=20, ADDRESS_BITS=12;
    wire [319:0] inputs;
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

    logic [319:0] features[0:DEPTH-1];
    logic [26:0] node[0:DEPTH-1];
    assign features[0]=inputs;
    for (genvar k=0; k<=DEPTH; k++) begin : level
        localparam int AW = k<ADDRESS_BITS ? k : ADDRESS_BITS;
        localparam int DW = k==DEPTH ? 5 : 27;
        localparam string FILE_NAME={"surface_detail_",8'(48+k/10),8'(48+k%10),".hex"};
        logic [DW-1:0] rom[0:(1<<AW)-1];
        initial $readmemh(FILE_NAME,rom);
        if (k==0) assign node[0]=rom[0];
        else begin
            wire [26:0] parent=node[k-1];
            wire signed [9:0] pixel=features[k-1][10*parent[14:10]+:10];
            wire signed [9:0] threshold=parent[9:0]^10'h200;
            wire [AW-1:0] address=AW'({parent[25:15],pixel>threshold});
            if (k==DEPTH) begin
                always_ff @(posedge clk) slot<=parent[26] ? parent[4:0] : rom[address];
            end else begin
                always_ff @(posedge clk) begin
                    node[k]<=parent[26] ? parent : rom[address];
                    features[k]<=features[k-1];
                end
            end
        end
    end
endmodule
