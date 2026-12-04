// Centered, edge-replicated 5x5 RGB8 window for a fixed-size RGB10 AXI4-Stream.
// Slot (row*5+col)*24 +: 24 is RRGGBB. Input frames must contain exactly
// FRAME_WIDTH pixels per active line and FRAME_HEIGHT lines. Output SOF/EOL
// are regenerated after a lookahead of 2*TAP_SPACING rows and columns.
// Neighbors sample (x+dx*TAP_SPACING,y+dy*TAP_SPACING), clamped to bounds.
module matte_window5 #(
    parameter integer FRAME_WIDTH = 2048,
    parameter integer FRAME_HEIGHT = 1152,
    parameter integer TAP_SPACING = 1
) (
    input  wire         aclk,
    input  wire         aresetn,
    input  wire [1:0]   profile,
    input  wire [31:0]  s_axis_tdata,
    input  wire         s_axis_tvalid,
    output wire         s_axis_tready,
    input  wire         s_axis_tuser,
    input  wire         s_axis_tlast,
    output reg  [599:0] m_taps,
    output reg          m_valid,
    input  wire         m_ready,
    output reg  [1:0]   m_profile,
    output reg          m_user,
    output reg          m_last
);
    localparam integer RADIUS = 2*TAP_SPACING;
    localparam integer HISTORY = 4*TAP_SPACING;
    localparam integer ROW_BITS = 24*HISTORY;
    localparam integer X_BITS = $clog2(FRAME_WIDTH + RADIUS);
    localparam integer PAD_Y_BITS = $clog2(FRAME_HEIGHT + RADIUS);
    localparam integer AGE_BITS = $clog2(HISTORY + 1);
    localparam integer Y_BITS = PAD_Y_BITS > AGE_BITS ? PAD_Y_BITS : AGE_BITS;
    localparam integer ADDR_BITS = FRAME_WIDTH > 1 ? $clog2(FRAME_WIDTH) : 1;

    // Virtual coordinates include the right and bottom flush areas.
    reg [X_BITS-1:0] req_x, pipe_x;
    reg [Y_BITS-1:0] req_y, pipe_y;
    reg pipe_valid;
    reg [1:0] frame_profile, pipe_profile;
    reg [23:0] pipe_rgb;
    wire advance = !m_valid || m_ready;
    wire req_real_x = req_x < X_BITS'(FRAME_WIDTH);
    wire req_real_y = req_y < Y_BITS'(FRAME_HEIGHT);
    wire need_pixel = req_real_x && req_real_y;
    assign s_axis_tready = aresetn && need_pixel && advance;
    wire issue = aresetn && advance && (!need_pixel || s_axis_tvalid);

    // The least-significant word contains the preceding row, followed by
    // progressively older rows. First-row replication excludes stale values.
    reg [ROW_BITS-1:0] line_ram [0:FRAME_WIDTH-1];
    reg [ROW_BITS-1:0] ram_q;
    reg [119:0] history [0:HISTORY-1]; // [0] = newest sampled column
    wire pipe_real_x = pipe_x < X_BITS'(FRAME_WIDTH);
    wire [23:0] row_pixel = pipe_y < Y_BITS'(FRAME_HEIGHT) ? pipe_rgb : ram_q[23:0];
    wire [23:0] row_at_age [0:HISTORY];
    assign row_at_age[0] = row_pixel;
    wire [119:0] source_column;
    genvar age, row_idx;
    generate
        for (age = 1; age <= HISTORY; age = age + 1) begin : delayed_row
            // Before line 'age', reuse the oldest valid row (the top border).
            assign row_at_age[age] = pipe_y >= Y_BITS'(age) ?
                ram_q[24*(age-1) +: 24] : row_at_age[age-1];
        end
        for (row_idx = 0; row_idx < 5; row_idx = row_idx + 1) begin : vertical_tap
            assign source_column[24*row_idx +: 24] = row_at_age[(4-row_idx)*TAP_SPACING];
        end
    endgenerate
    wire [119:0] column = pipe_real_x ? source_column : history[0];

    always @(posedge aclk) begin
        if (issue && req_real_x)
            ram_q <= line_ram[req_x[ADDR_BITS-1:0]];
        if (aresetn && advance && pipe_valid && pipe_real_x)
            line_ram[pipe_x[ADDR_BITS-1:0]] <= {ram_q[ROW_BITS-25:0], row_pixel};
    end

    integer r, col;
    always @(posedge aclk) begin
        if (!aresetn) begin
            req_x      <= 0;
            req_y      <= 0;
            pipe_valid <= 0;
            m_valid    <= 0;
            m_user     <= 0;
            m_last     <= 0;
        end else if (advance) begin
            pipe_valid <= issue;
            if (issue) begin
                if (need_pixel && s_axis_tuser)
                    frame_profile <= profile;
                pipe_profile <= need_pixel && s_axis_tuser ? profile : frame_profile;
                pipe_x <= req_x;
                pipe_y <= req_y;
                pipe_rgb <= {s_axis_tdata[29:22],s_axis_tdata[19:12],s_axis_tdata[9:2]};
                if (req_x == X_BITS'(FRAME_WIDTH + RADIUS - 1)) begin
                    req_x <= 0;
                    req_y <= req_y == Y_BITS'(FRAME_HEIGHT + RADIUS - 1) ? 0 : req_y + 1'b1;
                end else begin
                    req_x <= req_x + 1'b1;
                end
            end

            m_valid <= pipe_valid && pipe_x >= X_BITS'(RADIUS) && pipe_y >= Y_BITS'(RADIUS);
            if (pipe_valid) begin
                m_profile <= pipe_profile;
                m_user <= pipe_x == X_BITS'(RADIUS) && pipe_y == Y_BITS'(RADIUS);
                m_last <= pipe_x == X_BITS'(FRAME_WIDTH + RADIUS - 1);
                // At column 0 initialize all horizontal history to that edge.
                history[0] <= column;
                for (col = 1; col < HISTORY; col = col + 1)
                    history[col] <= pipe_x == 0 ? column : history[col-1];
                for (r = 0; r < 5; r = r + 1) begin
                    for (col = 0; col < 4; col = col + 1)
                        m_taps[(r*5+col)*24 +: 24] <=
                            history[(4-col)*TAP_SPACING-1][r*24 +: 24];
                    m_taps[(r*5+4)*24 +: 24] <= column[r*24 +: 24];
                end
            end
        end
    end

    // synthesis translate_off
    // Markers identify a malformed stream at its first offending transfer.
    always @(posedge aclk)
        if (s_axis_tvalid && s_axis_tready) begin
            if (s_axis_tuser !== (req_x == 0 && req_y == 0))
                $error("matte_window5 received an unexpected SOF marker");
            if (s_axis_tlast !== (req_x == X_BITS'(FRAME_WIDTH - 1)))
                $error("matte_window5 received an unexpected EOL marker");
        end
    // synthesis translate_on
endmodule
