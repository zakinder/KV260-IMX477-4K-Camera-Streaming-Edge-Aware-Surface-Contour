// Synthetic config/timing test. Run with the project as the simulator's CWD.
// Uses only the two small ROM fixtures in tb/unit/eye.
`timescale 1ns/1ps
module tb_rgb_matte_eye_regions;
    localparam int W=512, H=20, PIXELS=W*H, FRAMES=15;
    logic clk=0, rst_n=0;
    always #5 clk=~clk;
    bit s_valid,s_sof,s_eol,s_eof,cfg_eye_enable;
    logic [63:0] cfg_eye0_box,cfg_eye1_box,cfg_eye2_box,cfg_eye3_box;
    logic [3:0] cfg_eye_curve_mask,cfg_eye_curve_cap;
    logic [159:0] cfg_eye0_curve,cfg_eye1_curve,cfg_eye2_curve,cfg_eye3_curve;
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
            3,9: return 24'h202020;
            4,10: return 24'h643423;
            5,11: return 24'h505050;
            8: return 24'h282828;
            default: return 24'h373737;
        endcase
    endfunction
    function automatic logic [63:0] test_box(int frame_no, lane);
        int x0=1+lane*16+(frame_no==2 ? 2 : 0);
        return {16'(x0),16'd3,16'(x0+12),16'd15};
    endfunction
    // Curves 0 and 1 overlap to check deepest-region and slot-order selection.
    // Curve 2 has a reversed x pair and curve 3 has zero height. Both must
    // remain inactive even when their mask bits are set and valid boxes exist.
    function automatic logic [159:0] test_curve(int frame_no, lane);
        int dx=(frame_no==7) ? 7 : 0;
        if (frame_no==14 && lane>=2) begin
            int off=(lane-2)*12;
            // Exercise the top and bottom border and the upper coordinate bit.
            return {16'd0,16'd19,16'(480+off),16'(494+off),
                    16'(485+off),16'(495+off),16'(487+off),16'(499+off),
                    16'(488+off),16'(499+off)};
        end
        case(lane)
            0: return {16'd2,16'd16,16'(8+dx),16'(14+dx),16'(4+dx),16'(17+dx),
                       16'(12+dx),16'(21+dx),16'(14+dx),16'(14+dx)};
            1: return {16'd3,16'd16,{4{16'd10,16'd25}}};
            2: return {16'd2,16'd16,16'd30,16'd36,16'd35,16'd34,16'd30,16'd36,16'd30,16'd36};
            default: return {16'd4,16'd4,{4{16'd40,16'd48}}};
        endcase
    endfunction
    function automatic logic [3:0] curve_mask(int frame_no);
        if(frame_no<6) return 0;
        if(frame_no>=13) return 4'b1100;
        return 4'b1111;
    endfunction
    function automatic logic [3:0] curve_caps(int frame_no);
        if(frame_no==14) return 4'b0100;
        return frame_no==7 ? 4'b0010 : 4'b0001;
    endfunction
    function automatic int min2(int a,b);
        return a<b?a:b;
    endfunction
    function automatic int curve_margin(logic [159:0] shape, int x,y);
        int ys[2],left[4],right[4],span,part,frac,lo,hi;
        ys[0]=int'(unsigned'(shape[159:144]));
        ys[1]=int'(unsigned'(shape[143:128]));
        span=ys[1]-ys[0];
        if (span<=0 || y<ys[0] || y>ys[1]) return -1;
        for(int j=0;j<4;j++) begin
            left[j]=int'(unsigned'(shape[127-32*j -: 16]));
            right[j]=int'(unsigned'(shape[111-32*j -: 16]));
            if(right[j]<left[j]) return -1;
        end
        part=min2((3*(y-ys[0]))/span,2);
        frac=3*(y-ys[0])-part*span;
        lo=(left[part]*(span-frac)+left[part+1]*frac+span/2)/span;
        hi=(right[part]*(span-frac)+right[part+1]*frac+span/2)/span;
        return min2(min2(x-lo,hi-x),min2(y-ys[0],ys[1]-y));
    endfunction
    function automatic logic [23:0] expected_curve(int f,x,y);
        int tier=0,selected=0,margin,candidate,level;
        logic [3:0] mask,caps;
        mask=curve_mask(f); caps=curve_caps(f);
        if(f==11) return 24'hdedede;
        if(f==9 || f==10 || f==12) return 0;
        for(int j=0;j<4;j++) begin
            margin=curve_margin(test_curve(f,j),x,y);
            // 512-wide synthetic raster gives scaled thresholds 0, 1 and 2.
            candidate=mask[j] ? int'(margin>=0)+int'(margin>=1)+int'(margin>=2) : 0;
            if(candidate>tier) begin selected=j;tier=candidate; end
        end
        if(tier==0) return 0;
        // y=55 for the ordinary test and y=40 for the extended dark tail.
        level=(f==8 ? 2 : 4)-int'(caps[selected])-(3-tier);
        if(level<=0) return 24'h555555;
        case (level)
            1: return 24'h666666;
            2: return 24'h909090;
            3: return 24'haaaaaa;
            default: return 24'hb0b0b0;
        endcase
    endfunction
    function automatic logic [23:0] expected(int frame_no,x,y);
        int best=-1;
        if (frame_no>=6) return expected_curve(frame_no,x,y);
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
        if(best==0) return 24'h909090;
        return best==1 ? 24'haaaaaa : 24'hb0b0b0;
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
                cfg_eye_enable=(p==0) ? (f!=1 && f!=12) : (f==1 || f==12);
                cfg_eye_curve_mask=(p==0) ? curve_mask(f) : ~curve_mask(f);
                cfg_eye_curve_cap=(p==0) ? curve_caps(f) : ~curve_caps(f);
                cfg_eye0_curve=(p==0)?test_curve(f,0):'0;
                cfg_eye1_curve=(p==0)?test_curve(f,1):'0;
                cfg_eye2_curve=(p==0)?test_curve(f,2):'0;
                cfg_eye3_curve=(p==0)?test_curve(f,3):'0;
                cfg_eye0_box=(p==0)?test_box(f,0):'0;
                cfg_eye1_box=(p==0)?test_box(f,1):'0;
                cfg_eye2_box=(p==0)?test_box(f,2):'0;
                cfg_eye3_box=(p==0)?test_box(f,3):'0;
                s_valid=1;s_sof=p==0;s_eol=p%W==W-1;s_eof=p==PIXELS-1;
                {s_r,s_g,s_b}=source_color(f);
                @(negedge clk);
                if((f==2 || f==7 || f==8) && (p%13==5 || p%W==W-2)) begin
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
