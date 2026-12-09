// Raster RGB -> decoded quality-100, 4:4:4 JPEG RGB, including unit
// quantization, for chart profile 1. Other profiles pass through. A stripe
// holds at most eight lines. Right/bottom partial tiles replicate the edge.
// One shared 1-D butterfly processes 3 components x 4 passes x 8 vectors.
module matte_jpeg_q100 #(
    parameter integer FRAME_WIDTH = 2048,
    parameter integer FRAME_HEIGHT = 1152,
    parameter bit RUNTIME_SIZE = 0
) (
    input  wire aclk, aresetn,
    input  wire [23:0] s_rgb,
    input  wire [1:0] s_profile,
    input  wire s_valid, s_user, s_last,
    output wire s_ready,
    output wire [23:0] m_rgb,
    output wire [1:0] m_profile,
    output wire m_valid, m_user, m_last,
    input  wire m_ready,
    input wire [15:0] active_width, active_height
);
    wire [31:0] width_now = RUNTIME_SIZE ? {16'b0,active_width} : FRAME_WIDTH;
    wire [31:0] height_now = RUNTIME_SIZE ? {16'b0,active_height} : FRAME_HEIGHT;
    localparam integer X_BITS = FRAME_WIDTH > 1 ? $clog2(FRAME_WIDTH) : 1;
    localparam integer Y_BITS = FRAME_HEIGHT > 1 ? $clog2(FRAME_HEIGHT) : 1;
    localparam integer STRIPE_ROWS = FRAME_HEIGHT < 8 ? FRAME_HEIGHT : 8;
    localparam integer WORDS = FRAME_WIDTH * STRIPE_ROWS;
    localparam integer ADDR_BITS = WORDS > 1 ? $clog2(WORDS) : 1;
    localparam [2:0] FILL=0, GATHER=1, GATHER_END=2, TRANSFORM=3, SCATTER=4, DRAIN=5, TILE_BEGIN=6;
    reg [2:0] state;
    reg [X_BITS-1:0] x, tile_x;
    reg [Y_BITS-1:0] stripe_y;
    reg [2:0] row;
    wire [2:0] last_row = (height_now-32'(stripe_y) > 8) ? 3'd7 : 3'(height_now-1-32'(stripe_y));
    reg [5:0] pixel;
    wire [2:0] tile_row = pixel[5:3], tile_col = pixel[2:0];
    wire [X_BITS+2:0] tile_sample_x = {{3{1'b0}},tile_x} + (X_BITS+3)'(tile_col);
    wire [X_BITS-1:0] sample_x = tile_sample_x >= (X_BITS+3)'(width_now) ?
                                 X_BITS'(width_now-1) : tile_sample_x[X_BITS-1:0];
    wire [2:0] sample_row = tile_row > last_row ? last_row : tile_row;
    wire sample_in_bounds = (tile_row <= last_row) && (tile_sample_x < (X_BITS+3)'(width_now));
    wire [ADDR_BITS-1:0] raster_address = ADDR_BITS'(row*FRAME_WIDTH+x);
    wire [ADDR_BITS-1:0] sample_address = ADDR_BITS'(sample_row*FRAME_WIDTH+sample_x);
    (* ram_style = "block" *) reg [23:0] stripe [0:WORDS-1];
    reg [23:0] read_rgb;
    reg out_valid, out_user, out_last, drain_finished;
    wire bypass = (state == FILL) && (s_profile != 1);
    assign s_ready = state == FILL && (!bypass || m_ready);
    assign m_valid = bypass ? s_valid : out_valid;
    assign m_user = bypass ? s_user : out_user;
    assign m_last = bypass ? s_last : out_last;
    assign m_profile = bypass ? s_profile : 2'd1;
    assign m_rgb = bypass ? s_rgb : decoded_rgb(read_rgb[7:0], read_rgb[15:8], read_rgb[23:16]);
    wire issue_drain = state == DRAIN && !drain_finished && (!out_valid || m_ready);

    function automatic [23:0] centered_ycc(input [23:0] rgb);
        reg signed [31:0] r,g,b,y,cb,cr;
        begin
            r = 32'($signed({1'b0,rgb[23:16]}));
            g = 32'($signed({1'b0,rgb[15:8]}));
            b = 32'($signed({1'b0,rgb[7:0]}));
            y  = ((19595*r+38470*g+7471*b+32768) >>> 16)-128;
            cb = (-11059*r-21709*g+32768*b+32767) >>> 16;
            cr = (32768*r-27439*g-5329*b+32767) >>> 16;
            centered_ycc = {cr[7:0],cb[7:0],y[7:0]};
        end
    endfunction
    function automatic [7:0] clip_rgb(input signed [31:0] v);
        if (v < 0) clip_rgb = 0;
        else if (v > 255) clip_rgb = 255;
        else clip_rgb = v[7:0];
    endfunction
    function automatic [23:0] decoded_rgb(input signed [7:0] cy, cb, cr);
        reg signed [31:0] y,r,g,b;
        begin
            y = 128+32'(cy);
            r = y+((91881*cr+32768) >>> 16);
            g = y+((-22554*cb-46802*cr+32768) >>> 16);
            b = y+((116130*cb+32768) >>> 16);
            decoded_rgb = {clip_rgb(r),clip_rgb(g),clip_rgb(b)};
        end
    endfunction

    // A single shared address and mutually exclusive read/write phases permit
    // mapping this array to single-port synchronous memory.
    wire fill_write = state==FILL && !bypass && s_valid;
    wire scatter_write = state==SCATTER && sample_in_bounds;
    wire [ADDR_BITS-1:0] address = (state==FILL || state==DRAIN) ?
                                   raster_address : sample_address;
    wire [23:0] fill_ycc = centered_ycc(s_rgb);
    wire [23:0] scatter_ycc;
    localparam integer TILE_COUNT = (FRAME_WIDTH+7)/8;
    localparam integer TILE_BITS = TILE_COUNT > 1 ? $clog2(TILE_COUNT) : 1;
    wire [TILE_BITS-1:0] fill_tile = TILE_BITS'(x >> 3);
    wire [TILE_BITS-1:0] next_tile = TILE_BITS'(tile_x >> 3);
    reg [23:0] first_color [0:TILE_COUNT-1];
    reg flat_tile [0:TILE_COUNT-1];
    wire first_pixel = row==0 && (32'(x) & 7)==0;
    always @(posedge aclk) if (fill_write) begin
        if (first_pixel) begin
            first_color[fill_tile] <= fill_ycc;
            flat_tile[fill_tile] <= 1;
        end else if (first_color[fill_tile] != fill_ycc)
            flat_tile[fill_tile] <= 0;
    end
    always @(posedge aclk) begin
        if (fill_write || scatter_write)
            stripe[address] <= fill_write ? fill_ycc : scatter_ycc;
        else if (state==GATHER || issue_drain)
            read_rgb <= stripe[address];
    end

    reg gather_valid;
    reg [5:0] gather_pixel;
    reg [1:0] plane, pass;
    reg [2:0] vector_number;
    wire vertical = pass==1 || pass==2;
    wire [127:0] samples, transformed, bank_values;
    wire [191:0] bank_ycc;
    matte_q100_vector butterfly (.samples(samples), .pass(pass), .transformed(transformed));

    // Bank (row+column) modulo 8 gives every row and every column one
    // independent word per bank. The same rotation orders either vector.
    wire [2:0] gather_bank = gather_pixel[5:3]+gather_pixel[2:0];
    wire [2:0] scatter_bank = tile_row+tile_col;
    for (genvar b=0; b<8; b=b+1) begin : bank
        wire [2:0] lane = 3'(b)-vector_number;
        wire [2:0] bank_number = 3'(b)+vector_number;
        wire [2:0] index = state==TRANSFORM ? (vertical ? lane : vector_number) :
                           (gather_valid ? gather_pixel[5:3] : tile_row);
        wire [47:0] words;
        for (genvar p=0; p<3; p=p+1) begin : component
            reg [15:0] mem [0:7];
            always @(posedge aclk) begin
                if (gather_valid && gather_bank==b)
                    mem[index] <= 16'($signed(read_rgb[8*p +: 8]));
                else if (state==TRANSFORM && plane==p)
                    mem[index] <= transformed[16*lane +: 16];
            end
            assign words[16*p +: 16] = mem[index];
            assign bank_ycc[24*b+8*p +: 8] = words[16*p +: 8];
        end
        assign bank_values[16*b +: 16] = words[16*plane +: 16];
        assign samples[16*b +: 16] = bank_values[16*bank_number +: 16];
    end
    assign scatter_ycc = bank_ycc[24*scatter_bank +: 24];

    always @(posedge aclk) begin
        if (!aresetn) begin
            state <= FILL;
            x <= 0;
            row <= 0;
            stripe_y <= 0;
            tile_x <= 0;
            pixel <= 0;
            gather_valid <= 0;
            out_valid <= 0;
            drain_finished <= 0;
        end else begin
            gather_valid <= state==GATHER;
            gather_pixel <= pixel;
            case (state)
            FILL: if (fill_write) begin
                if (x == X_BITS'(width_now-1)) begin
                    x <= 0;
                    if (row == last_row) begin
                        row <= 0;
                        tile_x <= 0;
                        pixel <= 0;
                        state <= TILE_BEGIN;
                    end else row <= row+1'b1;
                end else x <= x+1'b1;
            end
            TILE_BEGIN: begin
                // A constant YCbCr block has only a DC coefficient; its
                // reconstructed component equals the stored sample exactly.
                if (!flat_tile[next_tile]) state <= GATHER;
                else if (32'(tile_x)+8 >= width_now) begin
                    drain_finished <= 0;
                    state <= DRAIN;
                end else tile_x <= tile_x + X_BITS'(8);
            end
            GATHER: begin
                pixel <= pixel+1'b1;
                if (pixel==63) state <= GATHER_END;
            end
            GATHER_END: begin
                plane <= 0;
                pass <= 0;
                vector_number <= 0;
                state <= TRANSFORM;
            end
            TRANSFORM: begin
                vector_number <= vector_number+1'b1;
                if (vector_number==7) begin
                    pass <= pass+1'b1;
                    if (pass==3) begin
                        plane <= plane+1'b1;
                        if (plane==2) begin
                            pixel <= 0;
                            state <= SCATTER;
                        end
                    end
                end
            end
            SCATTER: begin
                pixel <= pixel+1'b1;
                if (pixel==63) begin
                    if (32'(tile_x)+8 >= width_now) begin
                        drain_finished <= 0;
                        state <= DRAIN;
                    end else begin
                        tile_x <= tile_x + X_BITS'(8);
                        state <= TILE_BEGIN;
                    end
                end
            end
            DRAIN: begin
                if (issue_drain) begin
                    out_valid <= 1;
                    out_user <= (x==0 && row==0 && stripe_y==0);
                    out_last <= (x==X_BITS'(width_now-1));
                    if (x==X_BITS'(width_now-1)) begin
                        x <= 0;
                        if (row==last_row) begin
                            row <= 0;
                            drain_finished <= 1;
                        end else row <= row+1'b1;
                    end else x <= x+1'b1;
                end else if (drain_finished && m_ready) begin
                    if (height_now-32'(stripe_y) <= 8) stripe_y <= 0;
                    else stripe_y <= stripe_y + Y_BITS'(8);
                    out_valid <= 0;
                    state <= FILL;
                end
            end
            default: state <= FILL;
            endcase
        end
    end
endmodule
