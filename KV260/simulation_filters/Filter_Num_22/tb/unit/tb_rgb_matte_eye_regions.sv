// Synthetic config/timing test. Run with the project as the simulator's CWD.
// Uses only the two small ROM fixtures in tb/unit/eye.
`timescale 1ns/1ps
module tb_rgb_matte_eye_regions;
    localparam int W=512, H=20, PIXELS=W*H, FRAMES=36;
    logic clk=0, rst_n=0;
    always #5 clk=~clk;
    bit s_valid,s_sof,s_eol,s_eof,cfg_eye_enable;
    bit cfg_eye_glint_enable;
    logic [3:0] cfg_eye_warm_mask;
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
    // The isolated neutral peak differs from its surround by more than the
    // spatial filter's threshold. The passing pixel therefore has an exact
    // known position and amplitude before the catchlight detector.
    function automatic logic [23:0] glint_scene(int f, x, y);
        int ramp;
        if (f==27) begin
            if ((x==42 && y==0) || (x==44 && y==H-1) || (x==W-1 && y==9) ||
                (x==8 && y==1) || (x==W-2 && y==7)) return 24'h373737;
            return 24'h080808;
        end
        if (f == 17) begin
            ramp=25+2*min2(18,(x<198 ? 0 : x-198));
            return {3{8'(ramp)}};
        end
        if (f == 21) return x < 35 ? 24'h080808 : 24'h373737; // Horizontal step.
        if (f>=22 && f<=24) begin
            // Make a bright isolated local maximum with a precisely known
            // 4..7-pixel horizontal reference, exercising the 9/10/11 tiers.
            if (x==36 && y==6) return 24'h373737;
            if (x>=34 && x<=38 && y>=4 && y<=8) return 24'h080808;
            return {3{8'(46-(f-22))}};
        end
        if (f==25)
            return (x==36 && y==6) ? 24'h404040 : 24'h080808; // Already-bright grade.
        if (f == 20)
            return 24'h373737; // Constant neutral, including after each EOL.
        if (x == 2 && y == 9) return 24'h373737; // Insufficient history on this row.
        if (x == 240 && y == 10) return 24'h373737; // Outside the permitted boxes.
        if (x == 48 && y == 8) return 24'h50342E; // Warm feature at similar brightness.
        if (x == 400 && y == 15) return 24'h1e1e1e; // Dark iris impulse.
        if ((x == 36 && y == 6) || (x == 416 && y == 10)) return 24'h373737;
        return 24'h080808;
    endfunction
    function automatic logic [23:0] warm_source(int f);
        case (f)
            28,34: return 24'h373737; // Level 4 in the deep interior.
            29,32: return 24'h44342b; // Warm medium source, level 3.
            30: return 24'h34231d;    // Warm dark source, level 1.
            31: return 24'h40352c;    // R-G = 11, just below threshold.
            33: return 24'h41352c;    // R-G = 12, exactly eligible.
            default: return 24'h2f211d; // Deliberately elevated base RGB.
        endcase
    endfunction

    function automatic logic [23:0] expected_warm(int f,x,y);
        int d=min2(min2(x-32,48-x),min2(y-3,15-y));
        int level,min_level,rr,gg,bb;
        bit warm_lobe = f!=32 && f!=34;
        logic [23:0] base,swatch;
        base=f==35 ? 24'h5a5a5a : 24'h0;
        if (d<0) return base;
        // Both contours are identical. The lower descriptor index wins ties.
        // y=11 is exactly the first lower-third row. d=2 is the deep tier.
        case (f)
            28,34: level=4;
            30: level=1;
            35: level=2;
            default: level=3;
        endcase
        level-=2-min2(d,2);
        if(level<0) level=0;
        if(warm_lobe && f!=28 && f!=31 && y>=11 && d<2) begin
            case(level)
                0: swatch=24'h726862;
                1: swatch=24'h86786c;
                default: swatch=24'hb0927e;
            endcase
        end else begin
            if(warm_lobe && y<11 && level>=4) level=3;
            case(level)
                0: swatch=24'h555555;
                1: swatch=24'h666666;
                2: swatch=24'h909090;
                3: swatch=24'haaaaaa;
                default: swatch=24'hb0b0b0;
            endcase
        end
        // Base 90 in frame 35 deliberately falls between the level-zero
        // neutral and warm sums. The guard must inspect the final swatch.
        rr=int'(swatch[23:16]); gg=int'(swatch[15:8]); bb=int'(swatch[7:0]);
        min_level=f==35 ? 3*90+32 : 32;
        return rr+gg+bb>=min_level ? swatch : base;
    endfunction

    function automatic logic [63:0] test_box(int frame_no, lane);
        int x0=1+lane*16+(frame_no==2 ? 2 : 0);
        if (frame_no>=15) begin
            if (frame_no==27) return lane==0 ? {16'd0,16'd0,16'(W),16'(H)} : 64'b0;
            if (frame_no==17)
                return lane==0 ? {16'd202,16'd3,16'd215,16'd16} : 64'b0;
            case (lane)
                0: return {16'd25,16'd2,16'd60,16'd17};
                1: return {16'd383,16'd2,16'd436,16'd19};
                2: return {16'd0,16'd2,16'd15,16'd18};
                default: return 0;
            endcase
        end
        return {16'(x0),16'd3,16'(x0+12),16'd15};
    endfunction
    // Curves 0 and 1 overlap to check deepest-region and slot-order selection.
    // Curve 2 has a reversed x pair and curve 3 has zero height. Both must
    // remain inactive even when their mask bits are set and valid boxes exist.
    function automatic logic [159:0] test_curve(int frame_no, lane);
        int dx=(frame_no==7) ? 7 : 0;
        if (frame_no>=28 && lane<2) return {16'd3,16'd15,{4{16'd32,16'd48}}};
        if (frame_no==26 && lane==0) return {16'd2,16'd12,{4{16'd32,16'd40}}};
        if (frame_no>=15) return 0; // No scleral pixels in the catchlight fixtures.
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
        if(frame_no<6 || frame_no==19) return 0;
        if(frame_no>=28) return 4'b0011;
        if(frame_no>=15) return 4'b0001;
        if(frame_no>=13) return 4'b1100;
        return 4'b1111;
    endfunction
    function automatic logic [3:0] curve_caps(int frame_no);
        if(frame_no==26 || frame_no>=28) return 0;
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
        if (frame_no>=28) return expected_warm(frame_no,x,y);
        if (frame_no>=15) begin
            // Frames 16, 18 and 19 independently disable catchlight, master eye
            // processing and curved mode, respectively. The box-only mode in
            // frame 19 can still brighten the two neutral peaks as sclera.
            if (frame_no==19) begin
                if ((x==36 && y==6) || (x==416 && y==10) || (x==2 && y==9)) return 24'hb0b0b0;
                return 0;
            end
            if (frame_no==27) begin
                if ((x==8 && y==1) || (x==W-2 && y==7)) return 24'h909090;
                return 0;
            end
            if (frame_no==26 && x==36 && y==6) return 24'hb0b0b0; // Sclera owns this pixel.
            if (frame_no==25 && x==36 && y==6) return 24'hdedede;
            if (frame_no>=22 && frame_no<=24 && x==36 && y==6)
                return frame_no==22 ? 24'h555555 : 24'h666666;
            if ((frame_no==15 || frame_no==26) && ((x==36 && y==6) || (x==416 && y==10)))
                return 24'h909090;
            return 0;
        end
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
                cfg_eye_enable=(p==0) ? (f!=1 && f!=12 && f!=18) : (f==1 || f==12 || f==18);
                // Frame 34 enables only the higher-index, losing lobe.
                cfg_eye_warm_mask=(f<28 || f==32) ? 0 : (f==34 ? 4'b0010 : 4'b0001);
                if (p!=0) cfg_eye_warm_mask=~cfg_eye_warm_mask;
                cfg_eye_glint_enable=(p==0) ? (f>=15 && f!=16) : (f<15 || f==16);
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
                if (f>=28) {s_r,s_g,s_b}=warm_source(f);
                else if (f>=15) {s_r,s_g,s_b}=glint_scene(f,p%W,p/W);
                else {s_r,s_g,s_b}=source_color(f);
                @(negedge clk);
                if((f==2 || f==7 || f==8 || f>=15) && (p%13==5 || p%W==W-2 || p%W==35 || p%W==416)) begin
                    {s_valid,s_sof,s_eol,s_eof}=0;
                    @(negedge clk);
                end
            end
        end
        {s_valid,s_sof,s_eol,s_eof}=0;
        repeat(8*W) @(negedge clk);
        if(count!=FRAMES*PIXELS) $fatal(1,"incomplete raster");
        $display("WARM_LOWER_LID_AND_HIGHLIGHT_CEILING_PASS");
        $display("CATCHLIGHT_SOURCE_AND_GAPS_PASS");
        $display("EYE_FRAME_METADATA_PASS %0d pixels",count);$finish;
    end
endmodule
