// Q8.4 separable raster averages. The RGB guide restarts at material edges.
// The slower luma average supplies local brightness context to the grade ROM.
module rgb_surface_guides #(parameter int WIDTH=2048, XW=$clog2(WIDTH+2)) (
    input logic clk, valid, first_row,
    input logic [XW-1:0] x,
    input logic [23:0] rgb,
    input logic [7:0] luma,
    output wire [7:0] guide[4]
);
    typedef logic [11:0] q4_t;
    typedef logic [7:0] rgb8_t;
    function automatic rgb8_t rounded(input q4_t value);
        return 8'((int'(value)+8)>>4);
    endfunction
    function automatic q4_t update_avg(input rgb8_t sample_value, input q4_t prior,
                                       input bit restart, input int shift);
        int target_value;
        target_value=int'(sample_value)*16;
        if (restart) return q4_t'(target_value);
        return q4_t'(int'(prior)+((target_value-int'(prior))>>>shift));
    endfunction
    function automatic bit edge_jump(input rgb8_t a,b);
        return int'(a)-int'(b)>12 || int'(b)-int'(a)>12;
    endfunction
    q4_t across[4],above[4],horizontal[4],vertical[4];
    rgb8_t source[4],mid[4];
    logic [2:0] edge_x,edge_y;
    assign {source[0],source[1],source[2],source[3]}={rgb,luma};
    for(genvar c=0;c<4;c++) begin : lane
        q4_t line[WIDTH];
        assign above[c]=line[x];
        if(c<3) begin
            assign edge_x[c]=edge_jump(source[c],rounded(across[c]));
            assign edge_y[c]=edge_jump(mid[c],rounded(above[c]));
        end
        assign horizontal[c]=update_avg(source[c],across[c],x==0 || (c<3 && (|edge_x)),c<3 ? 2 : 3);
        assign mid[c]=rounded(horizontal[c]);
        assign vertical[c]=update_avg(mid[c],above[c],first_row || (c<3 && (|edge_y)),c<3 ? 2 : 3);
        assign guide[c]=rounded(vertical[c]);
        always_ff @(posedge clk) if(valid) begin
            across[c]<=horizontal[c];
            line[x]<=vertical[c];
        end
    end
endmodule

// Q8.4 separable raster averages. The RGB guide restarts at material edges.
// The slower luma average supplies local brightness context to the grade ROM.
module rgb_surface_palette_index #(parameter int WIDTH=2048, XW=$clog2(WIDTH+2)) (
    input logic clk, valid, first_row,
    input logic [XW-1:0] x,
    input logic [23:0] rgb,
    input logic [7:0] luma,
    output logic [4:0] slot
);
    function automatic int clip_bin(input int value, upper);
        return value<0 ? 0 : (value>upper ? upper : value);
    endfunction

    wire [7:0] guide[4];
    rgb_surface_guides #(.WIDTH(WIDTH),.XW(XW)) guides (.clk,.valid,.first_row,.x,.rgb,.luma,.guide);
    logic [17:0] address;
    logic [4:0] table_rom[0:262143], lookup;
    initial $readmemh("matte_surface.hex",table_rom);
    always_ff @(posedge clk) begin
        if(valid) address <= {
            6'((int'(guide[0])+2*int'(guide[1])+int'(guide[2]))>>4),
            5'(clip_bin((int'(guide[0])-int'(guide[1])+12)>>>1,31)),
            4'(clip_bin((int'(guide[1])-int'(guide[2])+12)>>>2,15)),
            3'(clip_bin(((int'(guide[3])-int'(luma))>>>2)+4,7))};
        lookup<=table_rom[address];
        slot<=lookup;
    end
endmodule
