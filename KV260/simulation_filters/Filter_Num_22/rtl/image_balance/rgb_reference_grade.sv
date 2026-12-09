// RGB888 in, one pixel per clock. The 12 registers align the result with the
// parallel gamma (2), local contrast (6) and saturation (4) stages, gaps included.
module rgb_reference_grade #(
    parameter string INIT_FILE = "reference_balance.hex"
)(
    input  logic        clk,
    input  logic [7:0]  s_r, s_g, s_b,
    output logic [23:0] m_rgb
);
    function automatic logic [7:0] opponent(input logic [7:0] a, b);
        logic signed [9:0] shifted;
        shifted = $signed({2'b00,a}) - $signed({2'b00,b}) + 10'sd32;
        if (shifted <= 0) return 8'd0;
        if (shifted >= 64) return 8'd128;
        return {shifted[6:0],1'b0};
    endfunction

    logic [7:0] y1, u1, v1;
    logic [23:0] source_delay[7], mapped[5], offset7, color7;
    rgb_tetrahedral_lut #(.NX(17), .NY(9), .NZ(9), .INIT_FILE(INIT_FILE)) transfer (
        .clk, .s_x({1'b0,y1}), .s_y({1'b0,u1}), .s_z({1'b0,v1}), .m_offset(offset7)
    );
    rgb_add_offset add_delta (.s_rgb(source_delay[6]), .s_offset(offset7), .m_rgb(color7));

    always_ff @(posedge clk) begin
        logic [15:0] luma_sum;
        luma_sum = 16'd77*s_r + 16'd150*s_g + 16'd29*s_b + 16'd128;
        y1 <= luma_sum[15:8];
        u1 <= opponent(s_r,s_g);
        v1 <= opponent(s_g,s_b);
        source_delay[0] <= {s_r,s_g,s_b};
        for (int i=1; i<7; i++) source_delay[i] <= source_delay[i-1];
        mapped[0] <= color7;
        for (int i=1; i<5; i++) mapped[i] <= mapped[i-1];
    end
    assign m_rgb = mapped[4];
endmodule
