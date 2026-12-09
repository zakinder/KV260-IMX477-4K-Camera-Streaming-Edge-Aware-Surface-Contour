// Two changing 2x2 maps. Check the public stage-4 taps against arithmetic
// on the preceding frames, including IIR, RGB extremes, borders and gaps.
`timescale 1ns/1ps
module tb_rgb_regional_tiles;
    localparam int W=8, H=8, FRAMES=3;
    bit clk, rst_n, s_valid, s_sof, s_eol;
    logic [23:0] rgb;
    logic [7:0] tile_y_s4, tile_rb_s4;
    logic tile_ready_s4;
    always #5 clk = !clk;
    rgb_local_contrast #(.TX(2), .TY(2), .XW(4), .YW(4), .REGIONAL_CHROMA(1)) dut (
        .clk, .rst_n, .cfg_enable(1'b1), .cfg_tile_w(4'd4), .cfg_tile_h(4'd4), .cfg_height(4'd8),
        .cfg_inv_tw(17'd16384), .cfg_inv_th(17'd16384), .cfg_detail('0), .cfg_equal('0),
        .cfg_mid(8'd128), .cfg_limit('0), .s_valid, .s_sof, .s_eol,
        .s_r(rgb[23:16]), .s_g(rgb[15:8]), .s_b(rgb[7:0]), .tile_y_s4, .tile_rb_s4, .tile_ready_s4,
        .sts_busy(), .m_valid(), .m_sof(), .m_eol(), .m_r(), .m_g(), .m_b()
    );

    function automatic logic [23:0] color(input int frame, quadrant);
        logic [23:0] palette[4];
        if (frame == 0) palette = '{24'h0018fa,24'hf09008,24'h205032,24'h909090};
        else palette = '{24'hc0c080,24'h1000ff,24'hf00400,24'h082050};
        return palette[quadrant];
    endfunction
    function automatic int measure(input int frame, tile, component);
        logic [23:0] p;
        int r,g,b,v;
        p=color(frame,tile);
        r=int'(p[23:16]); g=int'(p[15:8]); b=int'(p[7:0]);
        if (component == 0) return (77*r+150*g+29*b)>>8;
        v=128+r-b;
        return v<0 ? 0 : v>255 ? 255 : v;
    endfunction
    function automatic int prediction(input int f, x, y, component);
        int nodes[4], fx, fy, top, bottom;
        if (f == 0) return 128;
        for (int i=0;i<4;i++) begin
            nodes[i] = measure(0,i,component);
            if (f == 2) nodes[i] += (measure(1,i,component)-nodes[i]) >>> 1;
        end
        fx=x<=2 ? 0 : x>=6 ? 256 : (x-2)*64;
        fy=y<=2 ? 0 : y>=6 ? 256 : (y-2)*64;
        top=nodes[0]*(256-fx)+nodes[1]*fx;
        bottom=nodes[2]*(256-fx)+nodes[3]*fx;
        return (top*(256-fy)+bottom*fy+32768)>>16;
    endfunction

    bit [3:0] valid;
    logic [16:0] expect_pipe[4];
    int sent, received;
    always @(posedge clk) begin
        if (rst_n) begin
            if (valid[3]) begin
                if ({tile_ready_s4,tile_y_s4,tile_rb_s4} !== expect_pipe[3])
                    $fatal(1,"Tile mismatch at pixel %0d: expected %h got %h",received,expect_pipe[3],
                           {tile_ready_s4,tile_y_s4,tile_rb_s4});
                received++;
            end
            for (int k=3;k>0;k--) expect_pipe[k]=expect_pipe[k-1];
            valid={valid[2:0],s_valid};
            if (s_valid) begin
                int f,x,y;
                f=sent/(W*H); x=sent%W; y=(sent/W)%H;
                expect_pipe[0]={f!=0,8'(prediction(f,x,y,0)),8'(prediction(f,x,y,1))};
                sent++;
            end
        end
    end

    initial begin
        repeat (4) @(negedge clk);
        rst_n=1;
        for (int f=0;f<FRAMES;f++) begin
            for (int p=0;p<W*H;p++) begin
                if (p%7 == 0) begin {s_valid,s_sof,s_eol}='0; @(negedge clk); end
                rgb=color(f,2*((p/W)/4)+(p%W)/4);
                s_valid=1; s_sof=(p==0); s_eol=(p%W==W-1);
                @(negedge clk);
            end
            {s_valid,s_sof,s_eol}='0;
            repeat (200) @(negedge clk);
        end
        if (received!=FRAMES*W*H) $fatal(1,"Missing tile outputs: %0d",received);
        $display("REGIONAL_TILES_PASS: %0d paired measurements",received);
        $finish;
    end
endmodule
