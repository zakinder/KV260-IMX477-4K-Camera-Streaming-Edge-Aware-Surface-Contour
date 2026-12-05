// Broader source color and texture distinguish surfaces with similar local RGB.
module rgb_surface_bands #(parameter int WIDTH=2048, XW=$clog2(WIDTH+2), parameter bit DETAIL=0) (
    input logic clk, valid, first_row,
    input logic [XW-1:0] x,
    input logic [23:0] rgb,
    input logic [7:0] luma,
    output logic [4:0] slot,
    input logic [1:0] eye_band,
    input logic [19:0] eye_offsets,
    output wire wide_lid, eye_entry_enabled
);
    wire [7:0] fast[4];
    rgb_surface_guides #(.WIDTH(WIDTH),.XW(XW)) fast_guide
        (.clk,.valid,.first_row,.x,.rgb,.luma,.guide(fast));

    logic [7:0] previous_y;
    always_ff @(posedge clk) if(valid) previous_y<=luma;
    wire [7:0] texture_in = x==0 ? 0 :
        (luma>=previous_y ? luma-previous_y : previous_y-luma);

    wire [7:0] mean[10];
    wire [7:0] scan_rgb[3];
    for(genvar i=0;i<10;i++) begin : context_lane
        localparam int SHIFT = i >= 7 ? 7 : (i >= 3 && i < 6 ? 5 : 3);
        wire [7:0] sample;
        if(i==6) assign sample=texture_in;
        else if(i>=7) assign sample=rgb[23-8*(i-7)-:8];
        else assign sample=rgb[23-8*(i%3)-:8];
        logic [11:0] across;
        logic [11:0] line[WIDTH];
        function automatic logic [11:0] blend(input logic [7:0] value, input logic [11:0] prior, input logic restart);
            int target;
            target=int'(value)*16;
            return restart ? 12'(target) : 12'(int'(prior)+((target-int'(prior))>>>SHIFT));
        endfunction
        wire [11:0] horizontal=blend(sample,across,x==0);
        wire [7:0] intermediate=8'((int'(horizontal)+8)>>4);
        wire [11:0] vertical=blend(intermediate,line[x],first_row);
        assign mean[i]=8'((int'(vertical)+8)>>4);
        if(i>=3 && i<6) assign scan_rgb[i-3]=intermediate;
        always_ff @(posedge clk) if(valid) begin
            across<=horizontal;
            line[x]<=vertical;
        end
    end

    function automatic logic signed [9:0] brightness(input logic [7:0] r,g,b);
        return 10'((int'(r)+2*int'(g)+int'(b))>>2);
    endfunction
    wire [23:0] group_rgb[6];
    assign group_rgb[0]={fast[0],fast[1],fast[2]};
    assign group_rgb[1]=rgb;
    assign group_rgb[2]={mean[0],mean[1],mean[2]};
    assign group_rgb[3]={mean[3],mean[4],mean[5]};
    assign group_rgb[4]={scan_rgb[0],scan_rgb[1],scan_rgb[2]};
    assign group_rgb[5]={mean[7],mean[8],mean[9]};

    localparam int DEPTH=15;
    wire [21*10-1:0] input_features;
    wire signed [9:0] local_luma[6];
    for(genvar j=0;j<6;j++) begin : color_features
        // Slots 12 through 14 retain the first profile's texture and luma deltas.
        localparam int BASE=(j<4 ? j*3 : j*3+3)*10;
        wire [7:0] r=group_rgb[j][23:16],g=group_rgb[j][15:8],b=group_rgb[j][7:0];
        assign local_luma[j]=brightness(r,g,b);
        assign input_features[BASE+:10]=local_luma[j];
        assign input_features[BASE+10+:10]=10'(int'(r)-int'(g));
        assign input_features[BASE+20+:10]=10'(int'(g)-int'(b));
    end
    assign input_features[120+:10]={2'b0,mean[6]};
    assign input_features[130+:10]=local_luma[1]-local_luma[2];
    assign input_features[140+:10]=local_luma[2]-local_luma[3];
    if (DETAIL) begin : fine_selector
        rgb_surface_detail_tree #(.WIDTH(WIDTH),.XW(XW)) lookup
            (.clk, .valid, .first_row, .x, .rgb, .base(input_features), .slot, .eye_band, .eye_offsets, .wide_lid, .eye_entry_enabled);
    end else begin : band_selector
        assign eye_entry_enabled=1'b0;
        assign wide_lid=1'b0;
        logic [21*10-1:0] features[0:DEPTH-1];
        assign features[0]=input_features;
        // One independent ROM read per level and clock. The fitted tree chooses an
        // existing palette slot. No coordinate or stored reference pixel is a feature.
        logic [14:0] node[0:DEPTH-1];
        logic [DEPTH-1:0] path[0:DEPTH];
        assign path[0]='0;
        for(genvar k=0;k<=DEPTH;k++) begin : level
            localparam string FILE_NAME={"surface_bands_",8'(48+k/10),8'(48+k%10),".hex"};
            localparam int WORD_WIDTH=(k==DEPTH) ? 5 : 15;
            logic [WORD_WIDTH-1:0] rom[0:(1<<k)-1];
            initial $readmemh(FILE_NAME,rom);
            if(k==0) assign node[0]=rom[0];
            else begin
                wire [k-1:0] next_address=k'(path[k-1]<<1) |
                    k'($signed(features[k-1][10*node[k-1][14:10]+:10]) >
                       $signed(node[k-1][9:0]^10'h200));
                if(k==DEPTH) always_ff @(posedge clk) slot<=rom[next_address];
                else begin
                    always_ff @(posedge clk) begin
                        features[k]<=features[k-1];
                        path[k]<=DEPTH'(next_address);
                        node[k]<=rom[next_address];
                    end
                end
            end
        end
    end
endmodule

// A separable three-sample median selects a complete palette color at the
// middle luminance. Protected centers bypass the filter; protected neighbors
// are excluded so an eye pixel cannot tint the adjacent surface.
module rgb_band_median #(parameter int WIDTH=2048, HEIGHT=1152)(
    input logic clk,rst_n,s_valid,s_sof,s_eol,s_protect,
    input logic [23:0] s_rgb,
    output logic m_valid,m_sof,m_eol,m_eof,
    output logic [23:0] m_rgb
);
    localparam int XW=$clog2(WIDTH+2), YW=$clog2(HEIGHT+2);
    wire [7:0] y=8'((77*int'(s_rgb[23:16])+150*int'(s_rgb[15:8])+29*int'(s_rgb[7:0]))>>8);
    wire [32:0] incoming={s_protect,y,s_rgb};
    wire [32:0] w[9];
    logic valid,sof,eol;
    rgb_window3x3 #(.DW(11),.MAX_W(WIDTH),.XW(XW),.YW(YW)) window (
        .clk,.rst_n,.cfg_width(XW'(WIDTH)),.cfg_height(YW'(HEIGHT)),
        .s_valid,.s_sof,.s_eol,.s_r(incoming[32:22]),.s_g(incoming[21:11]),.s_b(incoming[10:0]),
        .m_valid(valid),.m_sof(sof),.m_eol(eol),.sts_overrun(),.w);
    function automatic logic [31:0] median3(input logic [31:0] a,b,c);
        logic ab,bc;
        ab=a[31:24]<=b[31:24]; bc=b[31:24]<=c[31:24];
        if ((ab && bc) || (c[31:24]<=b[31:24] && b[31:24]<=a[31:24])) return b;
        if ((b[31:24]<=a[31:24] && a[31:24]<=c[31:24]) ||
            (c[31:24]<=a[31:24] && a[31:24]<=b[31:24])) return a;
        return c;
    endfunction
    logic [31:0] row_median[3];
    logic [23:0] center;
    logic protect;
    wire [31:0] accepted[9];
    for(genvar i=0;i<9;i++)
        assign accepted[i]=w[i][32] ? w[4][31:0] : w[i][31:0];
    for(genvar j=0;j<3;j++)
        always_ff @(posedge clk) row_median[j]<=median3(accepted[3*j],accepted[3*j+1],accepted[3*j+2]);
    wire [31:0] result=median3(row_median[0],row_median[1],row_median[2]);
    always_ff @(posedge clk) begin
        center<=w[4][23:0];
        protect<=w[4][32];
        m_rgb<=protect ? center : result[23:0];
    end
    logic [YW-1:0] row;
    logic [3:0] tags;
    always_ff @(posedge clk or negedge rst_n)
        if(!rst_n) begin row<=0;tags<=0;{m_valid,m_sof,m_eol,m_eof}<=0; end
        else begin
            if(valid && eol) row<=row==YW'(HEIGHT-1) ? '0 : row+1'b1;
            tags<={valid,sof,eol,valid && eol && row==YW'(HEIGHT-1)};
            {m_valid,m_sof,m_eol,m_eof}<=tags;
        end
endmodule
