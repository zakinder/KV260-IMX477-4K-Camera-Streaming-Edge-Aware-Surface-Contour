// Six-clock tetrahedral interpolation. Coordinates use four fractional
// bits. A coordinate at the upper grid endpoint uses the last cell and a
// fraction of 16. The four nonnegative weights always sum to 16.
module rgb_tetrahedral_lut #(
    parameter int NX=17, NY=9, NZ=9,
    parameter string INIT_FILE="reference_balance.hex"
)(
    input  logic        clk,
    input  logic [8:0]  s_x, s_y, s_z,
    output logic [23:0] m_offset
);
    localparam int N=NX*NY*NZ, AW=$clog2(N);
    localparam int SX=NY*NZ, SY=NZ, DIAGONAL=SX+SY+1;
    logic [23:0] lut [0:N-1];
    initial $readmemh(INIT_FILE, lut);
    typedef struct packed {logic [4:0] fraction; logic [AW-1:0] stride;} axis_t;

    logic [AW-1:0] base1, address2[4];
    axis_t largest1, smallest1;
    logic [4:0] middle1, weight2[4], weight3[4];
    logic [23:0] corner3[4];
    logic [11:0] product4[4][3], pair5[2][3];

    always_ff @(posedge clk) begin
        axis_t high, mid, low, swap;
        logic [4:0] ix, iy, iz;
        logic end_x, end_y, end_z;
        end_x = s_x == 9'(16*(NX-1));
        end_y = s_y == 9'(16*(NY-1));
        end_z = s_z == 9'(16*(NZ-1));
        ix = end_x ? 5'(NX-2) : s_x[8:4];
        iy = end_y ? 5'(NY-2) : s_y[8:4];
        iz = end_z ? 5'(NZ-2) : s_z[8:4];
        base1 <= AW'(SX)*AW'(ix) + AW'(SY)*AW'(iy) + AW'(iz);
        high = {{end_x,s_x[3:0]},AW'(SX)};
        mid  = {{end_y,s_y[3:0]},AW'(SY)};
        low  = {{end_z,s_z[3:0]},AW'(1)};
        if (high.fraction < mid.fraction) begin swap=high; high=mid; mid=swap; end
        if (mid.fraction < low.fraction) begin swap=mid; mid=low; low=swap; end
        if (high.fraction < mid.fraction) begin swap=high; high=mid; mid=swap; end
        largest1 <= high;
        middle1 <= mid.fraction;
        smallest1 <= low;

        address2[0] <= base1;
        address2[1] <= base1 + largest1.stride;
        address2[2] <= base1 + AW'(DIAGONAL) - smallest1.stride;
        address2[3] <= base1 + AW'(DIAGONAL);
        weight2[0] <= 5'd16 - largest1.fraction;
        weight2[1] <= largest1.fraction - middle1;
        weight2[2] <= middle1 - smallest1.fraction;
        weight2[3] <= smallest1.fraction;

        for (int k=0; k<4; k++) begin
            corner3[k] <= lut[address2[k]];
            weight3[k] <= weight2[k];
            for (int c=0; c<3; c++)
                product4[k][c] <= corner3[k][23-8*c -: 8] * weight3[k];
        end
        for (int c=0; c<3; c++) begin
            logic [11:0] rounded;
            pair5[0][c] <= product4[0][c] + product4[1][c];
            pair5[1][c] <= product4[2][c] + product4[3][c];
            rounded = pair5[0][c] + pair5[1][c] + 12'd8;
            m_offset[23-8*c -: 8] <= rounded[11:4];
        end
    end
endmodule

// Each byte is an independently rounded signed offset biased by 128.
module rgb_add_offset(
    input  logic [23:0] s_rgb, s_offset,
    output logic [23:0] m_rgb
);
    for (genvar c=0; c<3; c++) begin : channel
        wire signed [9:0] value = $signed({2'b00,s_rgb[8*c +: 8]}) +
                                  $signed({2'b00,s_offset[8*c +: 8]}) - 10'sd128;
        assign m_rgb[8*c +: 8] = value < 0 ? 8'd0 : value > 255 ? 8'd255 : value[7:0];
    end
endmodule
