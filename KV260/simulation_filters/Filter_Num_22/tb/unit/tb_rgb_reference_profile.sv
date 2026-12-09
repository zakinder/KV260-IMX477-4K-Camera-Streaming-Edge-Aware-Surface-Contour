// Transition regression: real histogram measurements, back-to-back frames,
// valid gaps and both hysteresis directions. Scoreboard by emitted frame.
`timescale 1ns/1ps
module tb_rgb_reference_profile;
    localparam int W=48, H=24, PIXELS=W*H, FRAMES=140;
    bit clk, rst_n, s_valid, s_sof, s_eol;
    logic [7:0] s_r, s_g, s_b, m_r, m_g, m_b;
    logic m_valid, m_sof, m_eol, m_eof;
    always #5 clk = !clk;
    rgb_image_balance #(.FRAME_WIDTH(W), .FRAME_HEIGHT(H)) dut (.*);

    bit expected[FRAMES], active;
    int written, at_smoother, emitted, smooth_frame, output_frame;
    int entries, exits, retained_high, retained_low, cold_pixels, regional_changes;

    always @(posedge clk) begin
        if (rst_n) begin
            if (s_valid && s_sof) begin
                bit previous;
                previous = active;
                if (dut.linked_pedestal >= 12) active = 1;
                else if (dut.linked_pedestal <= 6) active = 0;
                else if (active) retained_high++;
                else retained_low++;
                if (active && !previous) entries++;
                if (!active && previous) exits++;
                expected[written++] = active;
            end
            if (dut.saturated.valid) begin
                if (!dut.g_reference.region_valid[5]) begin
                    if (dut.g_reference.graded_rgb !== dut.g_reference.base_rgb)
                        $fatal(1, "Applied a regional correction before a map was available");
                    cold_pixels++;
                end else if (dut.g_reference.graded_rgb != dut.g_reference.base_rgb) regional_changes++;
                for (int c=0; c<3; c++) begin
                    int difference;
                    difference = int'(dut.g_reference.graded_rgb[8*c +: 8]) - int'(dut.g_reference.base_rgb[8*c +: 8]);
                    if (difference < -24 || difference > 24) $fatal(1, "Unbounded regional correction");
                end
                smooth_frame = at_smoother / PIXELS;
                if (smooth_frame >= written ||
                    dut.saturated.sof !== (at_smoother % PIXELS == 0) ||
                    dut.g_reference.use_graded_input !== expected[smooth_frame])
                    $fatal(1, "Smoother profile alignment at pixel %0d", at_smoother);
                at_smoother++;
            end
            if (m_valid) begin
                output_frame = emitted / PIXELS;
                if (output_frame >= written ||
                    m_sof !== (emitted % PIXELS == 0) ||
                    m_eol !== (emitted % W == W-1) ||
                    m_eof !== (emitted % PIXELS == PIXELS-1) ||
                    dut.g_reference.use_graded_output !== expected[output_frame])
                    $fatal(1, "Output profile or markers at pixel %0d", emitted);
                if ({m_r,m_g,m_b} !== (expected[output_frame] ? dut.bilateral_rgb : dut.surface_rgb))
                    $fatal(1, "Wrong color profile at output pixel %0d", emitted);
                emitted++;
            end
        end
    end

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;
        for (int f=0; f<FRAMES; f++) begin
            for (int p=0; p<PIXELS; p++) begin
                logic [7:0] floor_level, shade;
                if (p % 43 == 11) begin
                    {s_valid,s_sof,s_eol} = '0;
                    @(negedge clk);
                end
                case ((f/10)%4)
                    0: floor_level = 8;
                    1: floor_level = 28;
                    2: floor_level = 9;
                    default: floor_level = 1;
                endcase
                shade = (p % 8 == 0) ? 0 : 8'(p % 137);
                s_valid = 1; s_sof = p == 0; s_eol = p % W == W-1;
                s_r = floor_level + shade;
                s_g = floor_level + shade + 3;
                s_b = floor_level + shade + 1;
                @(negedge clk);
            end
        end
        {s_valid,s_sof,s_eol} = '0;
        repeat (12*W+256) @(negedge clk);
        if (written != FRAMES || emitted != FRAMES*PIXELS || at_smoother != emitted ||
            entries < 2 || exits < 2 || retained_high == 0 || retained_low == 0 ||
            cold_pixels == 0 || regional_changes == 0)
            $fatal(1, "Incomplete transition coverage: in=%0d pixels=%0d entries=%0d exits=%0d held=%0d/%0d",
                   written, emitted, entries, exits, retained_high, retained_low);
        $display("REFERENCE_PROFILE_PASS: %0d frames, %0d entries, %0d exits", written, entries, exits);
        $finish;
    end
endmodule
