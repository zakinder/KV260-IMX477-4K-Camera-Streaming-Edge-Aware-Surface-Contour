// Standalone balance bench for balance-only runs and split-language simulation.
// The corrected final frame is the input to the VHDL clustering regression.
`timescale 1ns/1ps
module preprocess_raw #(
    parameter int FRAME_WIDTH = 2048,
    parameter int FRAME_HEIGHT = 1152,
    parameter bit REFERENCE_BALANCE = 1,
    parameter integer PRESERVE_CAMERA_GAIN = 0,
    parameter bit MATTE_SIX = 0,
    parameter int SURFACE_GRADE = 0
);
    localparam int PIXELS = FRAME_WIDTH * FRAME_HEIGHT;
    bit clk;
    always #5 clk = !clk;
    bit rst_n, s_valid, s_sof, s_eol;
    logic [7:0] s_r, s_g, s_b, m_r, m_g, m_b;
    logic m_valid, m_sof, m_eol, m_eof;
    rgb_image_balance #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT),
                        .REFERENCE_BALANCE(REFERENCE_BALANCE), .PRESERVE_CAMERA_GAIN(PRESERVE_CAMERA_GAIN))
        preprocess (.*);

    byte unsigned pixels [0:3*PIXELS-1];
    integer frames, dst, frame_out = 0, position = 0;

    // The balance tap and the classifier input are independent captures.
    if (MATTE_SIX) begin : g_matte
        logic valid, sof, eol, eof;
        logic [7:0] r, g, b;
        integer out_fd, pos = 0, frame = 0;
        bit eyes_enabled, glints_enabled;
        logic [63:0] boxes [0:3];
        // Descriptor bits 160, 161 and 162 select active, shade cap and warm rim.
        logic [163:0] curves [0:3];
        wire [3:0] curve_mask, curve_cap, warm_mask;
        for (genvar k=0; k<4; k++) begin
            assign curve_mask[k] = curves[k][160];
            assign curve_cap[k] = curves[k][161];
            assign warm_mask[k] = curves[k][162];
        end
        initial begin
            eyes_enabled = $test$plusargs("EYE_WHITES");
            glints_enabled = $test$plusargs("EYE_GLINTS");
            if (eyes_enabled) $readmemh("eye_regions.hex", boxes);
            else foreach (boxes[i]) boxes[i] = '0;
            if ($test$plusargs("EYE_CURVES")) $readmemh("eye_curves.hex", curves);
            else foreach (curves[i]) curves[i] = '0;
        end
        rgb_matte_preconditioner #(.SURFACE_GRADE(SURFACE_GRADE), .FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT)) matte (
            .clk, .rst_n, .s_valid(m_valid), .s_sof(m_sof), .s_eol(m_eol), .s_eof(m_eof),
            .s_r(m_r), .s_g(m_g), .s_b(m_b),
            .cfg_eye_enable(eyes_enabled), .cfg_eye0_box(boxes[0]), .cfg_eye1_box(boxes[1]),
            .cfg_eye2_box(boxes[2]), .cfg_eye3_box(boxes[3]),
            .cfg_eye_curve_mask(curve_mask), .cfg_eye_curve_cap(curve_cap),
            .cfg_eye_glint_enable(glints_enabled), .cfg_eye_warm_mask(warm_mask),
            .cfg_eye0_curve(curves[0][159:0]), .cfg_eye1_curve(curves[1][159:0]),
            .cfg_eye2_curve(curves[2][159:0]), .cfg_eye3_curve(curves[3][159:0]),
            .m_valid(valid), .m_sof(sof), .m_eol(eol), .m_eof(eof),
            .m_r(r), .m_g(g), .m_b(b)
        );
        initial begin
            out_fd = $fopen("rtl_matte.rgb","wb");
            if (out_fd == 0) $fatal(1,"Cannot create rtl_matte.rgb");
        end
        always @(posedge clk) begin
            #1;
            if (rst_n && valid === 1'b1) begin
                if (frame >= frames || sof !== (pos == 0) ||
                    eol !== (pos % FRAME_WIDTH == FRAME_WIDTH-1) || eof !== (pos == PIXELS-1))
                    $fatal(1,"Invalid matte stream in frame %0d at pixel %0d",frame+1,pos);
                if ($isunknown({r,g,b})) $fatal(1,"Unknown matte pixel");
                if (frame == frames-1) $fwrite(out_fd,"%c%c%c",r,g,b);
                if (pos == PIXELS-1) begin frame++; pos = 0; end
                else pos++;
            end else if (rst_n && {valid,sof,eol,eof} !== 4'b0000)
                $fatal(1,"Invalid matte control during blanking");
        end
        final begin
            if (pos != 0 || frame != frames) $error("Incomplete matte frames");
            $fclose(out_fd);
        end
    end

    task automatic blank(input int cycles);
        s_valid = 0;
        s_sof = 0;
        s_eol = 0;
        repeat (cycles) @(negedge clk);
    endtask

    always @(posedge clk) begin
        #1;
        if (rst_n) begin
            if (m_valid === 1'b1) begin
                if (frame_out >= frames ||
                    m_sof !== (position == 0) ||
                    m_eol !== (position % FRAME_WIDTH == FRAME_WIDTH-1) ||
                    m_eof !== (position == PIXELS-1))
                    $fatal(1,"Incorrect preprocessing markers in frame %0d at pixel %0d",frame_out+1,position);
                if ($isunknown({m_r,m_g,m_b})) $fatal(1,"Unknown corrected pixel %0d",position);
                if (frame_out == frames-1 || $test$plusargs("ALL_FRAMES"))
                    $fwrite(dst,"%c%c%c",m_r,m_g,m_b);
                if (position == PIXELS-1) begin
                    frame_out++;
                    $display("Image balance: completed frame %0d/%0d", frame_out, frames);
                    position = 0;
                end else position++;
            end else if ({m_valid,m_sof,m_eol,m_eof} !== 4'b0000)
                $fatal(1,"Unexpected preprocessing control during blanking");
        end
    end

    initial begin
        string input_name, output_name;
        int src, copied, test_gaps;
        if (!$value$plusargs("TEST_GAPS=%d",test_gaps)) test_gaps = 0;
        if (!$value$plusargs("FRAMES=%d",frames)) frames = 6;
        if (!$value$plusargs("INPUT=%s",input_name)) input_name = "input.rgb";
        if (!$value$plusargs("OUTPUT=%s",output_name)) output_name = "rtl_corrected.rgb";
        if (frames < 1 || FRAME_WIDTH < 1 || FRAME_HEIGHT < 1)
            $fatal(1,"Invalid dimensions or frame count");
        src = $fopen(input_name,"rb");
        if (!src) $fatal(1,"Cannot open %s",input_name);
        copied = $fread(pixels,src);
        if (copied != 3*PIXELS || $fgetc(src) != -1)
            $fatal(1,"Expected %0d RGB bytes in %s",3*PIXELS,input_name);
        $fclose(src);
        dst = $fopen(output_name,"wb");
        if (!dst) $fatal(1,"Cannot create %s",output_name);
        repeat (4) @(negedge clk);
        rst_n = 1;
        blank(1024);
        for (int frame=0; frame<frames; frame++) begin
            for (int p=0; p<PIXELS; p++) begin
                if (test_gaps != 0 && (p % FRAME_WIDTH + 3*(p / FRAME_WIDTH)) % 7 == 0) blank(1);
                s_valid = 1;
                s_sof = p == 0;
                s_eol = p % FRAME_WIDTH == FRAME_WIDTH-1;
                {s_r,s_g,s_b} = {pixels[3*p],pixels[3*p+1],pixels[3*p+2]};
                @(negedge clk);
            end
            blank(12*FRAME_WIDTH+8192);
        end
        if (frame_out != frames || position != 0)
            $fatal(1,"Received %0d complete frames and %0d extra pixels",frame_out,position);
        $fclose(dst);
        $display("PREPROCESS_FRAME_PASS: %0d frames of %0dx%0d",frame_out,FRAME_WIDTH,FRAME_HEIGHT);
        $finish;
    end
endmodule
