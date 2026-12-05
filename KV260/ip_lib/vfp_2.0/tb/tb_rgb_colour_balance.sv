// Set DIRECTED=1 for a 16x8 cast-pattern regression without input files.
// Image mode reads RRGGBB hex and writes the corrected last frame.
`timescale 1ns/1ps
module tb_rgb_colour_balance #(
    parameter bit DIRECTED = 0,
    parameter int W = DIRECTED ? 16 : 2048, H = DIRECTED ? 8 : 1152,
    parameter int NF = 4,
    parameter string IN_HEX = "input_rgb.hex", OUT_HEX = "balanced_rgb.hex"
);
    bit clk = 0;
    always #5 clk = ~clk;
    bit passed;
    bit rst_n, valid_i, sof_i, eol_i, eof_i;
    logic valid_o, sof_o, eol_o, eof_o;
    logic [29:0] rgb_i, rgb_o;
    int x_i, y_i, x_o, y_o;


    logic [23:0] img [0:W*H-1];
    int gr, gb, fo, received;
    int clustered_count;
    logic cluster_valid, cluster_sof, cluster_eol, cluster_eof;
    logic [23:0] cluster_rgb;
    tb_cluster_colour_ports dut(.*);

    typedef struct packed {
        logic valid, sof, eol, eof;
        int x, y;
        logic [29:0] rgb;
    } sample_t;
    sample_t expected, prev_sample;

    function automatic int gain(input longint numerator, denominator);
        longint q;
        q = (numerator << 12) / denominator;
        return q < 2048 ? 2048 : q > 16384 ? 16384 : int'(q);
    endfunction
    function automatic logic [7:0] apply_gain(input int pixel, scale);
        int rounded;
        rounded = (pixel * scale + 2048) >> 12;
        return rounded > 255 ? 8'hff : 8'(rounded);
    endfunction
    task automatic drive(input bit valid, input int frame, idx);
        logic [7:0] r, g, b, corrected_r, corrected_b;
        @(negedge clk);
        {r,g,b} = img[idx];
        valid_i = valid;
        x_i = idx % W;
        y_i = idx / W;
        sof_i = idx == 0;
        eol_i = x_i == W-1;
        eof_i = idx == W*H-1;
        // Nonzero discarded bits also exercise RGB10 -> RGB8 packing.
        rgb_i = {r,2'b11,g,2'b10,b,2'b01};
        corrected_r = apply_gain(r,frame >= 3 ? gr : 4096);
        corrected_b = apply_gain(b,frame >= 3 ? gb : 4096);
        expected = {valid,valid & sof_i,valid & eol_i,valid & eof_i,
                    x_i,y_i,corrected_r,2'b00,g,2'b00,corrected_b,2'b00};
    endtask
    always @(posedge clk) begin
        #1;
        if (rst_n) begin
            if ({valid_o,sof_o,eol_o,eof_o} !==
                {prev_sample.valid,prev_sample.sof,prev_sample.eol,prev_sample.eof})
                $fatal(1,"Control mismatch after %0d pixels",received);
            if (valid_o) begin
                if ({rgb_o,x_o,y_o} !== {prev_sample.rgb,prev_sample.x,prev_sample.y})
                    $fatal(1,"Pixel %0d (%0d,%0d) expected %h got %h",
                           received,x_o,y_o,prev_sample.rgb,rgb_o);
                if (!DIRECTED && received >= (NF-1)*W*H)
                    $fdisplay(fo,"%02x%02x%02x",rgb_o[29:22],rgb_o[19:12],rgb_o[9:2]);
                received++;
            end
        end
        if (rst_n && cluster_valid) begin
            int idx, frame;
            logic [23:0] palette;
            idx = clustered_count % (W*H);
            frame = clustered_count / (W*H) + 1;
            if ({cluster_sof,cluster_eol,cluster_eof} !==
                {(idx==0),(idx%W==W-1),(idx==W*H-1)})
                $fatal(1,"Cluster marker mismatch at pixel %0d",clustered_count);
            if (DIRECTED && idx < W*H-1) begin
                // Nearest K1 centroid for each of the two alternating inputs.
                if (frame < 3) palette = idx%2==0 ? 24'hb44840 : 24'h3d1f14;
                else           palette = idx%2==0 ? 24'h465a5a : 24'h28281e;
                if (cluster_rgb !== palette)
                    $fatal(1,"Cluster pixel %0d expected %h got %h",clustered_count,palette,cluster_rgb);
            end
            clustered_count++;
        end
        prev_sample = expected;
    end

    initial begin
        longint ar, ag, ab, nr, ng, nb;
        int n, gray, r, g, b, hi, lo;
        expected = '0;
        clustered_count=0; received=0; ar=0; ag=0; ab=0; nr=0; ng=0; nb=0; n=0; gray=0;
        prev_sample = '0;
        if (W < 1 || H < 1 || NF < 3) $fatal(1,"Need positive geometry and >=3 frames");
        if (DIRECTED) begin
            for (int i=0; i<W*H; i++)
                img[i] = (i % 2 == 0) ? 24'ha05028 : 24'h502814;
            img[W*H-1] = 24'hff20ee; // rejected for statistics, saturates after correction
        end else begin
            int fi;
            fi = $fopen(IN_HEX,"r");
            if (!fi) $fatal(1,"Cannot open %s",IN_HEX);
            foreach (img[i])
                if ($fscanf(fi,"%h",img[i]) != 1) $fatal(1,"Missing input pixel %0d",i);
            $fclose(fi);
            fo = $fopen(OUT_HEX,"w");
            if (!fo) $fatal(1,"Cannot write %s",OUT_HEX);
        end
        foreach (img[i]) begin
            r = img[i][23:16]; g = img[i][15:8]; b = img[i][7:0];
            hi = r>g ? r:g; if (b>hi) hi=b;
            lo = r<g ? r:g; if (b<lo) lo=b;
            if (hi >= 16 && hi < 250) begin
                n++; ar+=r; ag+=g; ab+=b;
                if (hi-lo <= hi/4) begin
                    gray++; nr+=r; ng+=g; nb+=b;
                end
            end
        end
        if (gray && gray >= n/32) begin ar=nr; ag=ng; ab=nb; end
        gr=4096; gb=4096;
        if (ar && ag && ab) begin gr=gain(ag,ar); gb=gain(ag,ab); end
        repeat (4) @(negedge clk);
        rst_n = 1;
        for (int f=1; f<=NF; f++) begin
            for (int i=0; i<W*H; i++) begin
                if (DIRECTED && i%7==0) drive(0,f,i);
                drive(1,f,i);
            end
            repeat (120) drive(0,f,0);
        end
        if (clustered_count != NF*W*H) $fatal(1,"Cluster count %0d",clustered_count);
        if (received != NF*W*H) $fatal(1,"Incorrect output count %0d",received);
        if (!DIRECTED) $fclose(fo);
        passed = 1;
        $display("PASS: %0d pixels, red/blue gains %0d/%0d (Q4.12)",received,gr,gb);
        $finish;
    end
endmodule
