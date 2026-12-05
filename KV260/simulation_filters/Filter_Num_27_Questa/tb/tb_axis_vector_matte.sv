`timescale 1ns/1ns
module tb_axis_vector_matte #(
    parameter int FRAME_WIDTH = 2048, FRAME_HEIGHT = 1152, MATCH_PREVIEW_RGB = 1, JPEG_BLOCKS = 1, TEXTURE_AWARE = 0, PORTRAIT_RECONSTRUCT = 1
);
    localparam int FRAME_PIXELS = FRAME_WIDTH * FRAME_HEIGHT;

    bit aclk = 0;
    always #1 aclk = ~aclk;
    logic aresetn;
    logic [31:0] s_axis_tdata, m_axis_tdata;
    logic s_axis_tvalid, s_axis_tready, s_axis_tuser, s_axis_tlast;
    logic m_axis_tvalid, m_axis_tready, m_axis_tuser, m_axis_tlast;
    logic [1:0] profile;
    axis_vector_matte #(
        .FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT),
        .MATCH_PREVIEW_RGB(MATCH_PREVIEW_RGB != 0), .JPEG_BLOCKS(JPEG_BLOCKS != 0), .TEXTURE_AWARE(TEXTURE_AWARE != 0),
        .PORTRAIT_RECONSTRUCT(PORTRAIT_RECONSTRUCT != 0)
    ) dut (.*);

    byte unsigned source [0:3*FRAME_PIXELS-1];
    string input_file, output_file;
    int width, height, pixels, input_fd, output_fd, bytes_read;
    int sent, received, cycles, quiet_cycles, held_cycles, next_progress;
    int seed, profile_number;
    bit source_held, sink_held, inject_stalls;
    logic [33:0] saved_output;
    bit [31:0] random_state;

    function automatic bit [31:0] xorshift(input bit [31:0] s);
        s ^= s << 13;
        s ^= s >> 17;
        return s ^ (s << 5);
    endfunction

    // One file per stage, in accepted raster order. Each stream has its own
    // counter because the centered windows have different flush latencies.
    string trace_dir;
    bit tracing;
    int stage_fd[0:2], stage_count[0:2], index_fd;
    logic [13:0] selected_index;
    always @(posedge aclk) if (dut.advance)
        selected_index <= dut.portrait.next_2[13:0];

    task automatic trace_pixel(input int stage, input logic [23:0] rgb,
                               input logic sof, eol);
        if ($isunknown({sof,eol,rgb}) || stage_count[stage] >= pixels ||
            sof !== (stage_count[stage] == 0) ||
            eol !== ((stage_count[stage] % width) == width-1))
            $fatal(1, "Bad stage %0d transfer at pixel %0d", stage, stage_count[stage]);
        $fwrite(stage_fd[stage], "%c%c%c", rgb[23:16], rgb[15:8], rgb[7:0]);
        stage_count[stage]++;
    endtask

    initial begin
        if (!$value$plusargs("INPUT=%s", input_file) ||
            !$value$plusargs("OUTPUT=%s", output_file) ||
            !$value$plusargs("WIDTH=%d", width) ||
            !$value$plusargs("HEIGHT=%d", height))
            $fatal(1, "Required arguments: +INPUT= +OUTPUT= +WIDTH= +HEIGHT=");
        if (width < 1 || height < 1 || width > 3840 || height > 2160)
            $fatal(1, "Unsupported test frame dimensions %0dx%0d", width, height);
        if (width != FRAME_WIDTH || height != FRAME_HEIGHT)
            $fatal(1, "Stimulus and DUT dimensions differ");
        if (!$value$plusargs("PROFILE=%d", profile_number)) profile_number = 0;
        if (profile_number < 0 || profile_number > 2) $fatal(1, "Invalid profile");
        profile = profile_number[1:0];
        pixels = width * height;
        inject_stalls = !$test$plusargs("NO_STALLS");
        if (!$value$plusargs("SEED=%d", seed)) seed = 401;
        random_state = (seed == 0) ? 1 : seed;

        input_fd = $fopen(input_file, "rb");
        if (input_fd == 0) $fatal(1, "Cannot open RGB stimulus %s", input_file);
        bytes_read = $fread(source, input_fd, 0, pixels*3);
        if (bytes_read != pixels*3 || $fgetc(input_fd) != -1)
            $fatal(1, "RGB stimulus must contain exactly %0d bytes", pixels*3);
        $fclose(input_fd);
        output_fd = $fopen(output_file, "wb");
        if (output_fd == 0) $fatal(1, "Cannot open RGB capture %s", output_file);

        tracing = $value$plusargs("TRACE_DIR=%s", trace_dir);
        if (tracing) begin
            foreach (stage_count[i]) stage_count[i] = 0;
            if (profile == 1) $fatal(1,"Portrait tracing requires a portrait profile");
            stage_fd[0] = $fopen({trace_dir,"/classifier.rgb"},"wb");
            stage_fd[1] = $fopen({trace_dir,"/median.rgb"},"wb");
            stage_fd[2] = $fopen({trace_dir,"/vote.rgb"},"wb");
            index_fd = $fopen({trace_dir,"/index.u16le"},"wb");
            if (stage_fd[0] == 0 || stage_fd[1] == 0 || stage_fd[2] == 0 || index_fd == 0)
                $fatal(1,"Cannot open stage trace files");
        end
        sent = 0;
        received = 0;
        next_progress = 64 * width;
        cycles = 0;
        quiet_cycles = 0;
        held_cycles = 0;
        source_held = 0;
        sink_held = 0;
        aresetn = 0;
        s_axis_tvalid = 0;
        s_axis_tdata = 0;
        s_axis_tuser = 0;
        s_axis_tlast = 0;
        m_axis_tready = 0;
        repeat (4) @(posedge aclk);

        // Drive on the falling edge. Sample the transfer preceding each rising-edge update.
        // Once VALID is presented, retain both payload and sidebands until READY.
        while (quiet_cycles < width + 16) begin
            @(negedge aclk);
            aresetn = 1;
            random_state = xorshift(random_state);
            m_axis_tready = !inject_stalls || random_state[3:2] != 2'b00;
            if (!source_held) begin
                s_axis_tvalid = sent < pixels && (!inject_stalls || random_state[1:0] != 2'b00);
                if (s_axis_tvalid) begin
                    s_axis_tdata = {2'b00, source[3*sent], 2'b00,
                        source[3*sent+1], 2'b00, source[3*sent+2], 2'b00};
                    s_axis_tuser = (sent == 0);
                    s_axis_tlast = ((sent % width) == width-1);
                end
            end
            @(posedge aclk);
            if ($isunknown({m_axis_tvalid, s_axis_tready}))
                $fatal(1, "Unknown AXI control at cycle %0d", cycles);
            if (sink_held && (m_axis_tvalid !== 1'b1 ||
                {m_axis_tuser,m_axis_tlast,m_axis_tdata} !== saved_output))
                $fatal(1, "DUT changed output under backpressure at cycle %0d", cycles);
            if (m_axis_tvalid && $isunknown({m_axis_tuser,m_axis_tlast,m_axis_tdata}))
                $fatal(1, "Unknown valid output at cycle %0d", cycles);

            if (tracing) begin
                if (dut.middle_valid && dut.middle_ready) begin
                    trace_pixel(0, dut.portrait_color, dut.middle_user, dut.middle_last);
                    if ($isunknown(selected_index)) $fatal(1,"Unknown class index");
                    $fwrite(index_fd,"%c%c",selected_index[7:0],{2'b0,selected_index[13:8]});
                end
                if (dut.raw_valid && dut.raw_ready)
                    trace_pixel(1, dut.raw_rgb, dut.raw_user, dut.raw_last);
                if (dut.clean_valid && dut.clean_ready)
                    trace_pixel(2, dut.clean_rgb, dut.clean_user, dut.clean_last);
            end
            source_held = s_axis_tvalid && !s_axis_tready;
            sink_held = m_axis_tvalid && !m_axis_tready;
            saved_output = {m_axis_tuser,m_axis_tlast,m_axis_tdata};
            if (sink_held) held_cycles++;
            if (s_axis_tvalid && s_axis_tready) sent++;
            if (m_axis_tvalid && m_axis_tready) begin
                if (received >= sent) $fatal(1, "Output count exceeds input count");
                if ({m_axis_tdata[31:30],m_axis_tdata[21:20],m_axis_tdata[11:10],m_axis_tdata[1:0]} !== 8'b0)
                    $fatal(1, "Nonzero RGB10 padding/low bits at pixel %0d", received);
                if (m_axis_tuser !== (received == 0) ||
                    m_axis_tlast !== ((received % width) == width-1))
                    $fatal(1, "Incorrect SOF/EOL at output pixel %0d", received);
                $fwrite(output_fd, "%c%c%c", m_axis_tdata[29:22], m_axis_tdata[19:12],
                    m_axis_tdata[9:2]);
                received++;
                if (received == width || received == next_progress || received == pixels) begin
                    $display("RTL progress: %0d/%0d rows (%0d%%), %0d/%0d output pixels",
                             received / width, height, 100 * received / pixels, received, pixels);
                    $fflush();
                    if (received == next_progress)
                        next_progress += 64 * width;
                end
            end
            if (received == pixels) quiet_cycles++;
            cycles++;
            if (cycles > 32*pixels + 500000)
                $fatal(1, "Timeout after %0d cycles, accepted %0d, produced %0d", cycles, sent, received);
        end
        if (sent != pixels || received != pixels) $fatal(1, "Frame length mismatch");
        if (tracing) begin
            for (int s=0; s<3; s++) begin
                if (stage_count[s] != pixels) $fatal(1,"Incomplete stage %0d",s);
                $fclose(stage_fd[s]);
            end
            $fclose(index_fd);
        end
        $fclose(output_fd);
        $display("RTL PASS  %0dx%0d  input=%0d output=%0d cycles=%0d output_stalls=%0d",
            width, height, sent, received, cycles, held_cycles);
        $finish;
    end
endmodule
