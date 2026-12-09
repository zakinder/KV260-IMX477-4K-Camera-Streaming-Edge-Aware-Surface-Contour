// CRC-32 over the independent integer model for all RGB888 inputs in
// R-major, B-minor order. Each RGB output contributes R, then G, then B.
`timescale 1ns/1ps
module tb_rgb_reference_grade;
    localparam int COLORS = 1<<24;
    localparam logic [31:0] EXPECTED_CRC = 32'h2801fdec;
    localparam logic [31:0] REGIONAL_CRC = 32'hf7cdd66b;
    bit clk, valid;
    bit [11:0] pipeline_valid;
    logic [23:0] source, result;
    logic [31:0] crc = '1;
    int seen, regional_seen;
    logic [31:0] regional_crc = '1;
    logic [23:0] regional_result;
    wire [7:0] local_rb = source[7:0];
    wire [8:0] rb_pos = local_rb <= 112 ? 9'd0 : local_rb >= 176 ? 9'd128 :
                        (({1'b0,local_rb}-9'd112) << 1);
    rgb_tetrahedral_lut #(.NX(17), .NY(17), .NZ(9), .INIT_FILE("regional_balance.hex")) region (
        .clk, .s_x({1'b0,source[23:16]}), .s_y({1'b0,source[15:8]}), .s_z(rb_pos), .m_offset(regional_result)
    );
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
        if (pipeline_valid[5]) begin
            regional_crc = crc_byte(crc_byte(crc_byte(regional_crc,regional_result[23:16]),
                                             regional_result[15:8]),regional_result[7:0]);
            regional_seen++;
        end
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
        if (regional_seen != COLORS || ~regional_crc !== REGIONAL_CRC)
            $fatal(1, "Regional grade: %0d values, CRC %08x, expected %08x", regional_seen, ~regional_crc, REGIONAL_CRC);
        $display("REFERENCE_GRADE_PASS: %0d inputs per table, CRC %08x/%08x", seen, ~crc, ~regional_crc);
        $finish;
    end
endmodule
