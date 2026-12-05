// Shared stimulus/monitor for the five standalone stage benches. An empty
// IN_HEX uses a deterministic RGB pattern. Set it to an RRGGBB file for images.
`timescale 1ns/1ps
module rgb_stage_image_driver #(
    parameter int W=2048, H=1152, NF=4, HBLANK=0, VBLANK=512,
    parameter string IN_HEX="", OUT_HEX="stage_rgb.hex"
)(
    output bit clk, rst_n, s_valid, s_sof, s_eol,
    output logic [7:0] s_r, s_g, s_b,
    input logic m_valid, m_sof, m_eol,
    input logic [7:0] m_r, m_g, m_b
);
    always #5 clk = ~clk;
    logic [23:0] pixels [W*H];
    int output_file, count = 0;

    always @(posedge clk) begin
        if (rst_n && m_valid) begin
            if (count >= NF*W*H || m_sof !== (count % (W*H) == 0) ||
                m_eol !== (count % W == W-1) || $isunknown({m_r,m_g,m_b}))
                $fatal(1, "Invalid output or marker at pixel %0d", count);
            if (count >= (NF-1)*W*H)
                $fdisplay(output_file, "%06x", {m_r,m_g,m_b});
            count++;
        end
    end

    task automatic blank(input int cycles);
        repeat (cycles) begin
            @(negedge clk);
            {s_valid,s_sof,s_eol} = '0;
        end
    endtask

    initial begin
        int input_file;
        if (W < 1 || H < 1 || NF < 1) $fatal(1, "Invalid image geometry or frame count");
        if (IN_HEX != "") begin
            input_file = $fopen(IN_HEX,"r");
            if (!input_file) $fatal(1,"Cannot read %s",IN_HEX);
            foreach (pixels[i])
                if ($fscanf(input_file,"%h",pixels[i]) != 1 || $isunknown(pixels[i]))
                    $fatal(1,"Missing or invalid RGB pixel %0d in %s",i,IN_HEX);
            $fclose(input_file);
        end else begin
            foreach (pixels[i])
                pixels[i] = {8'(32+i%96), 8'(24+(i/W)%64), 8'(40+i%80)};
        end
        output_file = $fopen(OUT_HEX,"w");
        if (!output_file) $fatal(1,"Cannot write %s",OUT_HEX);
        blank(4); rst_n = 1;
        for (int frame=0; frame<NF; frame++) begin
            for (int y=0; y<H; y++) begin
                for (int x=0; x<W; x++) begin
                    @(negedge clk);
                    s_valid = 1;
                    s_sof = x==0 && y==0;
                    s_eol = x==W-1;
                    {s_r,s_g,s_b} = pixels[y*W+x];
                end
                blank(HBLANK);
            end
            blank(VBLANK);
        end
        blank(4*W+32);
        if (count != NF*W*H) $fatal(1,"Received %0d pixels, expected %0d",count,NF*W*H);
        $fclose(output_file);
        $display("PASS %m: checked %0d pixels, wrote %s",count,OUT_HEX);
        $finish;
    end
endmodule
