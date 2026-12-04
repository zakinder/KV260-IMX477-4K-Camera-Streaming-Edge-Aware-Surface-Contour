// Causal broad RGB context of the current 5x5 mean. Sample columns 0,8,16,...
// State is unsigned RGB Q8.6; horizontal feedback weight is 31/32, vertical
// is 255/256. Seed each horizontal line from its first sample and first-row
// vertical state from that row. A partial final group uses its leading sample.
module matte_context #(
    parameter integer FRAME_WIDTH = 2048
) (
    input wire aclk,
    input wire aresetn,
    input wire advance,
    input wire valid,
    input wire sof,
    input wire eol,
    input wire [23:0] rgb,
    output wire [23:0] broad_rgb
);
    localparam integer GROUPS = (FRAME_WIDTH + 7) / 8;
    localparam integer AW = GROUPS > 1 ? $clog2(GROUPS) : 1;
    reg [2:0] phase;
    reg [AW-1:0] block_addr;
    reg first_row;
    reg [41:0] horizontal, ram_q, forwarded;
    reg use_forward;
    reg [23:0] group_rgb;
    reg [41:0] previous_row [0:GROUPS-1];

    wire take = aresetn && advance && valid;
    wire first_in_group = (phase == 0);
    wire take_sample = take && first_in_group;
    wire prefetch = take && ((phase == 7) || eol);
    wire [AW-1:0] next_addr = eol ? {AW{1'b0}} : block_addr + 1'b1;
    wire [41:0] prior_vertical = use_forward ? forwarded : ram_q;
    wire [41:0] next_horizontal, next_vertical;
    wire [23:0] fresh_rgb;
    genvar c;
    generate for (c=0; c<3; c=c+1) begin : chan
        wire [13:0] sample_q = {rgb[8*c +: 8], 6'b0};
        wire [13:0] old_h = horizontal[14*c +: 14];
        wire [13:0] old_v = prior_vertical[14*c +: 14];
        wire signed [15:0] h_diff = $signed({2'b00,sample_q}) - $signed({2'b00,old_h});
        wire [13:0] h_step = 14'((h_diff + 16'sd16) >>> 5);
        wire [13:0] h_new = block_addr == 0 ? sample_q : old_h + h_step;
        wire signed [15:0] v_diff = $signed({2'b00,h_new}) - $signed({2'b00,old_v});
        wire [13:0] v_step = 14'((v_diff + 16'sd128) >>> 8);
        wire [13:0] v_new = (sof || first_row) ? h_new : old_v + v_step;
        assign next_horizontal[14*c +: 14] = h_new;
        assign next_vertical[14*c +: 14] = v_new;
        assign fresh_rgb[8*c +: 8] = 8'((v_new + 14'd32) >> 6);
    end endgenerate

    // Read at the preceding group's final transfer, so the first sample of
    // the next group can use a synchronous RAM without another data register.
    // Forward the write on a one-column line which starts and ends a group.
    always @(posedge aclk) begin
        if (prefetch) begin
            ram_q <= previous_row[next_addr];
            use_forward <= take_sample && block_addr == next_addr;
            forwarded <= next_vertical;
        end
        if (take_sample)
            previous_row[block_addr] <= next_vertical;
    end
    assign broad_rgb = first_in_group ? fresh_rgb : group_rgb;
    always @(posedge aclk) begin
        if (!aresetn) begin
            phase <= 0;
            block_addr <= 0;
            first_row <= 1'b1;
        end else if (take) begin
            if (first_in_group) begin
                group_rgb <= fresh_rgb;
                horizontal <= next_horizontal;
            end
            if (eol) begin
                phase <= 0;
                block_addr <= 0;
                first_row <= 1'b0;
            end else begin
                phase <= phase + 1'b1;
                if (phase == 7)
                    block_addr <= next_addr;
                if (sof)
                    first_row <= 1'b1;
            end
        end
    end
endmodule
