// Scan completed lines to estimate a scene's dark and light RGB baselines.
// The output at a given location always describes earlier lines of the same
// frame. Eight samples per 64-pixel region vote robust minima and maxima.
module matte_scene_exposure #(
    parameter integer FRAME_WIDTH = 2048
) (
    input  wire        aclk, aresetn,
    input  wire        advance, valid, sof, eol,
    input  wire [23:0] rgb,
    output wire [23:0] shadow_rgb, highlight_rgb
);
    localparam integer GROUPS = (FRAME_WIDTH + 63) / 64;
    localparam integer SUM_BITS = $clog2(255 * GROUPS + 1);
    localparam integer Q_BITS = SUM_BITS + 6;
    localparam integer CALC = Q_BITS + 2;
    reg [5:0] phase;
    reg first_row;
    wire first_line = first_row || sof;
    wire take = advance && valid;
    wire sample = (phase[2:0] == 0);
    wire finish_group = eol || (phase == 63);

    always @(posedge aclk) begin
        if (!aresetn) begin
            phase <= 0;
            first_row <= 1'b1;
        end else if (take) begin
            phase <= eol ? 6'd0 : phase + 1'b1;
            if (eol)
                first_row <= 1'b0;
            else if (sof)
                first_row <= 1'b1;
        end
    end
    for (genvar c=0; c<3; c=c+1) begin : channel
        wire [7:0] value = rgb[8*c+:8];
        for (genvar high=0; high<2; high=high+1) begin : bound
            reg [7:0] group_extreme;
            reg [SUM_BITS-1:0] total;
            reg [Q_BITS-1:0] level;
            wire use_value = phase==0 || (sample &&
                       (high!=0 ? value>group_extreme : value<group_extreme));
            wire [7:0] next_extreme = use_value ? value : group_extreme;
            wire [SUM_BITS-1:0] extended = SUM_BITS'(next_extreme);
            wire [SUM_BITS-1:0] inclusive_total = total + extended;
            wire [Q_BITS-1:0] target_level = {inclusive_total,6'd0};
            wire signed [CALC-1:0] err =
                $signed({2'b0,target_level}) - $signed({2'b0,level});
            wire [Q_BITS-1:0] step = Q_BITS'((err + CALC'(64)) >>> 7);
            wire [CALC-1:0] scaled = CALC'(level) + CALC'(32*GROUPS);
            wire [7:0] average;
            if ((GROUPS & (GROUPS-1)) == 0) begin : shifted_average
                assign average = 8'(scaled >> (6+$clog2(GROUPS)));
            end else begin : reciprocal_average
                // floor(n/G) = floor(n*ceil(2^S/G)/2^S) whenever
                // n*G < 2^S. A constant multiply avoids a long divider.
                localparam integer N_BITS = $clog2(256*GROUPS+1);
                localparam integer SHIFT = N_BITS + $clog2(GROUPS);
                localparam longint unsigned RECIPROCAL =
                    ((64'd1 << SHIFT) + 64'(GROUPS)-1) / 64'(GROUPS);
                localparam integer R_BITS = $clog2(RECIPROCAL+1);
                wire [N_BITS-1:0] n = N_BITS'(scaled >> 6);
                wire [N_BITS+R_BITS-1:0] product = n * R_BITS'(RECIPROCAL);
                assign average = 8'(product >> SHIFT);
            end
            wire [7:0] out_level = first_line ? 8'd128 : average;
            if (high!=0) begin : highlight
                assign highlight_rgb[8*c+:8] = out_level;
            end else begin : shadow
                assign shadow_rgb[8*c+:8] = out_level;
            end
            always @(posedge aclk) begin
                if (!aresetn) begin
                    total <= 0;
                    level <= 0;
                end else if (take) begin
                    if (sample) group_extreme <= next_extreme;
                    if (eol) begin
                        total <= 0;
                        level <= first_line ? target_level : level + step;
                    end else if (finish_group) begin
                        total <= inclusive_total;
                    end
                end
            end
        end
    end
endmodule
