// CRC-32 over the independent integer model for all RGB888 inputs in
// R-major, B-minor order. Each RGB output contributes R, then G, then B.
`timescale 1ns/1ps
module tb_rgb_reference_grade;
    localparam int COLORS = 1<<24;
    localparam logic [31:0] EXPECTED_CRC = 32'hceb6bbf1;
    bit clk, valid;
    bit [11:0] pipeline_valid;
    logic [23:0] source, result;
    logic [31:0] crc = '1;
    int seen;
    always #5 clk = !clk;
    rgb_reference_grade dut (.clk, .s_r(source[23:16]), .s_g(source[15:8]),
                             .s_b(source[7:0]), .m_rgb(result));

    function automatic logic [31:0] crc_byte(input logic [31:0] state, input logic [7:0] value);
        logic [31:0] next_crc;
        next_crc = state ^ {24'd0,value};
        repeat (8) next_crc = (next_crc >> 1) ^ (next_crc[0] ? 32'hedb88320 : 32'd0);
        return next_crc;
    endfunction

    always_ff @(posedge clk) pipeline_valid <= {pipeline_valid[10:0],valid};
    always @(negedge clk) begin
        if (pipeline_valid[11]) begin
            crc = crc_byte(crc_byte(crc_byte(crc,result[23:16]),result[15:8]),result[7:0]);
            seen++;
        end
    end

    initial begin
        @(negedge clk);
        for (int p=0; p<COLORS; p++) begin
            // Bubbles exercise the fixed clock latency independently of data.
            if (p % 4093 == 0) begin valid = 0; @(negedge clk); end
            valid = 1;
            source = p[23:0];
            @(negedge clk);
        end
        valid = 0;
        repeat (13) @(negedge clk);
        if (seen != COLORS || ~crc !== EXPECTED_CRC)
            $fatal(1, "Reference grade: %0d colors, CRC %08x, expected %08x", seen, ~crc, EXPECTED_CRC);
        $display("REFERENCE_GRADE_PASS: %0d colors, CRC %08x", seen, ~crc);
        $finish;
    end
endmodule
