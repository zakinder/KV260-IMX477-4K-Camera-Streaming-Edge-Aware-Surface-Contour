// Synthetic config/timing test. Run with the project as the simulator's CWD.
// Uses only the two small ROM fixtures in tb/unit/eye.
`timescale 1ns/1ps
module tb_rgb_matte_eye_regions;
    localparam int W=64, H=20, PIXELS=W*H, FRAMES=6;
    logic clk=0, rst_n=0;
    always #5 clk=~clk;
    bit s_valid,s_sof,s_eol,s_eof,cfg_eye_enable;
    logic [63:0] cfg_eye0_box,cfg_eye1_box,cfg_eye2_box,cfg_eye3_box;
    logic [7:0] s_r,s_g,s_b;
    logic m_valid,m_sof,m_eol,m_eof;
    logic [7:0] m_r,m_g,m_b;
    rgb_matte_preconditioner #(
        .FRAME_WIDTH(W),.FRAME_HEIGHT(H),
        .CLASS_MAP_FILE("tb/unit/eye/test_grade.hex"),.PALETTE_FILE("tb/unit/eye/test_palette.hex")
    ) dut(.*);

    // Public synthetic test pattern. Frames 3, 4 and 5 exercise the dark
    // iris, saturated skin and bright-grade guards respectively.
    function automatic logic [23:0] source_color(int frame_no);
        case (frame_no)
            3: return 24'h202020;
            4: return 24'h643423;
            5: return 24'h505050;
            default: return 24'h373737;
        endcase
    endfunction
    function automatic logic [63:0] test_box(int frame_no, lane);
        int x0=1+lane*16+(frame_no==2 ? 2 : 0);
        return {16'(x0),16'd3,16'(x0+12),16'd15};
    endfunction
    function automatic int min2(int a,b);
        return a<b?a:b;
    endfunction
    function automatic logic [23:0] expected(int frame_no,x,y);
        int best=-1;
        if (frame_no==5) return 24'hdedede; // RGB555 expansion from 0x6F7B
        if (frame_no==1 || frame_no==3 || frame_no==4) return 0;
        for (int n=0;n<4;n++) begin
            int lo=1+n*16+(frame_no==2 ? 2 : 0);
            int dx=min2(x-lo,lo+11-x);
            int shift=(x-(lo+6)) >>> 2;
            int dy=min2(min2(y-3,14-y), min2(y-3-shift,14+shift-y));
            int margin=min2(min2(dx,dy),dx+dy-3);
            if (margin>best) best=margin;
        end
        if (best<0) return 0;
        // RIM_ONE and RIM_THREE both reduce to 1 on this diagnostic raster.
        return best==0 ? 24'h909090 : 24'hb0b0b0;
    endfunction
    int count=0;
    always @(posedge clk) begin
        #1;
        if(rst_n && m_valid) begin
            if(m_sof !== (count%PIXELS==0) || m_eol !== (count%W==W-1) || m_eof !== (count%PIXELS==PIXELS-1))
                $fatal(1,"bad emitted markers at %0d",count);
            if({m_r,m_g,m_b} !== expected(count/PIXELS,count%W,count/W%H))
                $fatal(1,"bad RGB at %0d got %h expected %h",count,
                       {m_r,m_g,m_b},expected(count/PIXELS,count%W,count/W%H));
            count++;
        end else if (rst_n && (m_sof || m_eol || m_eof)) $fatal(1,"marker without pixel-valid");
    end
    initial begin
        repeat(4) @(negedge clk);
        rst_n=1;
        for(int f=0; f<FRAMES; f++) begin
            for(int p=0; p<PIXELS; p++) begin
                // Corrupt every external config immediately after the first
                // accepted pixel. Only the metadata accompanying SOF may win.
                cfg_eye_enable=(p==0) ? f!=1 : f==1;
                cfg_eye0_box=(p==0)?test_box(f,0):'0;
                cfg_eye1_box=(p==0)?test_box(f,1):'0;
                cfg_eye2_box=(p==0)?test_box(f,2):'0;
                cfg_eye3_box=(p==0)?test_box(f,3):'0;
                s_valid=1;s_sof=p==0;s_eol=p%W==W-1;s_eof=p==PIXELS-1;
                {s_r,s_g,s_b}=source_color(f);
                @(negedge clk);
                if(f==2 && p%13==5) begin
                    {s_valid,s_sof,s_eol,s_eof}=0;
                    @(negedge clk);
                end
            end
        end
        {s_valid,s_sof,s_eol,s_eof}=0;
        repeat(8*W) @(negedge clk);
        if(count!=FRAMES*PIXELS) $fatal(1,"incomplete raster");
        $display("EYE_FRAME_METADATA_PASS %0d pixels",count);$finish;
    end
endmodule
