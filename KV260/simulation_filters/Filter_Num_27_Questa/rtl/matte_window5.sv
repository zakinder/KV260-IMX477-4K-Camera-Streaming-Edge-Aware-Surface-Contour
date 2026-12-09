// Centered, edge-replicated 5x5 RGB8 window for a fixed-size RGB10 AXI4-Stream.
// Slot (row*5+col)*24 +: 24 is RRGGBB. Input frames must contain exactly
// FRAME_WIDTH pixels per active line and FRAME_HEIGHT lines. Output SOF/EOL
// are regenerated after a lookahead of 2*max(TAP_SPACING,CONTEXT_SPACING).
// Set CONTEXT_SPACING>0 to expose a second centered 5x5 lattice sharing this
// line RAM. Both lattices and their SOF/EOL/profile advance together.
// Neighbors sample (x+dx*TAP_SPACING,y+dy*TAP_SPACING), clamped to bounds.
module matte_window5 #(
    parameter integer FRAME_WIDTH = 2048,
    parameter integer FRAME_HEIGHT = 1152,
    parameter integer TAP_SPACING = 1,
    parameter integer CONTEXT_SPACING = 0,
    parameter bit RUNTIME_SIZE = 0
) (
    input  wire         aclk,
    input  wire         aresetn,
    input  wire [1:0]   profile,
    input  wire [31:0]  s_axis_tdata,
    input  wire         s_axis_tvalid,
    output wire         s_axis_tready,
    input  wire         s_axis_tuser,
    input  wire         s_axis_tlast,
    output wire [599:0] m_taps,
    output reg          m_valid,
    input  wire         m_ready,
    output reg  [1:0]   m_profile,
    output reg          m_user,
    output reg          m_last,
    output wire [599:0] m_context_taps,
    input wire [15:0] active_width, active_height
);
    wire [31:0] width_now = RUNTIME_SIZE ? {16'b0,active_width} : FRAME_WIDTH;
    wire [31:0] height_now = RUNTIME_SIZE ? {16'b0,active_height} : FRAME_HEIGHT;
    localparam integer MAX_SPACING = TAP_SPACING > CONTEXT_SPACING ? TAP_SPACING : CONTEXT_SPACING;
    localparam integer RADIUS = 2*MAX_SPACING;
    localparam integer HISTORY = 2*RADIUS;
    localparam integer ROW_BITS = 24*HISTORY;
    localparam integer X_BITS = $clog2(FRAME_WIDTH + RADIUS);
    localparam integer Y_BITS = $clog2(FRAME_HEIGHT + RADIUS);
    localparam integer ADDR_BITS = FRAME_WIDTH > 1 ? $clog2(FRAME_WIDTH) : 1;

    // Virtual coordinates include the right and bottom flush areas.
    reg [X_BITS-1:0] req_x, pipe_x;
    reg [Y_BITS-1:0] req_y, pipe_y;
    reg pipe_valid;
    reg [1:0] frame_profile, pipe_profile;
    reg [23:0] pipe_rgb;
    wire advance = !m_valid || m_ready;
    wire req_real_x = req_x < X_BITS'(width_now);
    wire req_real_y = req_y < Y_BITS'(height_now);
    wire need_pixel = req_real_x && req_real_y;
    assign s_axis_tready = aresetn && need_pixel && advance;
    wire issue = aresetn && advance && (!need_pixel || s_axis_tvalid);

    // The least-significant word contains the preceding row, followed by
    // progressively older rows.
    // At 2048 pixels and above, use UltraRAM for the 32-row write-filled history.
    // This leaves block RAM available for palette tables and the camera system.
    (* ram_style = (FRAME_WIDTH >= 2048 && CONTEXT_SPACING >= 8) ? "ultra" : "auto" *)
    reg [ROW_BITS-1:0] line_ram [0:FRAME_WIDTH-1];
    reg [ROW_BITS-1:0] ram_q;
    wire pipe_real_x = pipe_x < X_BITS'(width_now);
    wire [23:0] row_pixel = pipe_y < Y_BITS'(height_now) ? pipe_rgb : ram_q[23:0];
    // Seed the complete column on its first row. This replicates the top
    // edge for either lattice without a chain of age-dependent tap muxes.
    wire [ROW_BITS+23:0] column_rows = {ram_q, row_pixel};
    always @(posedge aclk) begin
        if (issue && req_real_x)
            ram_q <= line_ram[req_x[ADDR_BITS-1:0]];
        if (aresetn && advance && pipe_valid && pipe_real_x)
            line_ram[pipe_x[ADDR_BITS-1:0]] <= pipe_y == 0 ?
                {HISTORY{row_pixel}} : column_rows[ROW_BITS-1:0];
    end

    // A tap at offset dx is RADIUS-dx columns behind the arriving sample.
    // Each lattice requires only its selected five rows in horizontal history.
    genvar lattice, row, col, age;
    generate
        for (lattice = 0; lattice < 2; lattice = lattice + 1) begin : grid
            localparam integer SPACING = lattice == 0 ? TAP_SPACING : CONTEXT_SPACING;
            wire [599:0] taps;
            if (lattice == 0) assign m_taps = taps;
            else assign m_context_taps = taps;
            if (SPACING > 0) begin : active
                localparam integer OLDEST = RADIUS + 2*SPACING;
                wire [119:0] source_column, column;
                reg [119:0] history [0:OLDEST-1];
                reg [119:0] left_column;
                always @(posedge aclk)
                    if (aresetn && advance && pipe_valid && pipe_x == 0)
                        left_column <= source_column;
                assign column = pipe_real_x ? source_column : history[0];
                for (age = 0; age < OLDEST; age = age + 1) begin : column_delay
                    always @(posedge aclk)
                        if (aresetn && advance && pipe_valid) begin
                            if (age == 0)
                                history[age] <= column;
                            else
                                history[age] <= history[age-1];
                        end
                end
                for (row = 0; row < 5; row = row + 1) begin : vertical
                    localparam integer ROW_AGE = RADIUS + (2-row)*SPACING;
                    // Only rows used by this lattice reach the shift registers.
                    assign source_column[24*row +: 24] = column_rows[24*ROW_AGE +: 24];
                    for (col = 0; col < 5; col = col + 1) begin : horizontal
                        localparam integer COL_AGE = RADIUS + (2-col)*SPACING;
                        localparam integer TAP_START = 24*(5*row+col);
                        wire [119:0] selected;
                        if (COL_AGE == 0) assign selected = column;
                        else if (COL_AGE <= RADIUS) assign selected = history[COL_AGE-1];
                        else if (COL_AGE >= FRAME_WIDTH + RADIUS) assign selected = left_column;
                        else assign selected = pipe_x < X_BITS'(COL_AGE) ?
                            left_column : history[COL_AGE-1];
                        reg [23:0] tap_q;
                        always @(posedge aclk)
                            if (aresetn && advance && pipe_valid)
                                tap_q <= selected[24*row +: 24];
                        assign taps[TAP_START +: 24] = tap_q;
                    end
                end
            end else begin : unused
                assign taps = 600'b0;
            end
        end
    endgenerate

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
                if (req_x == X_BITS'(width_now + RADIUS - 1)) begin
                    req_x <= 0;
                    req_y <= req_y == Y_BITS'(height_now + RADIUS - 1) ? 0 : req_y + 1'b1;
                end else begin
                    req_x <= req_x + 1'b1;
                end
            end

            m_valid <= pipe_valid && pipe_x >= X_BITS'(RADIUS) && pipe_y >= Y_BITS'(RADIUS);
            if (pipe_valid) begin
                m_profile <= pipe_profile;
                m_user <= pipe_x == X_BITS'(RADIUS) && pipe_y == Y_BITS'(RADIUS);
                m_last <= pipe_x == X_BITS'(width_now + RADIUS - 1);
            end
        end
    end

    // synthesis translate_off
    // Markers identify a malformed stream at its first offending transfer.
    always @(posedge aclk)
        if (s_axis_tvalid && s_axis_tready) begin
            if (s_axis_tuser !== (req_x == 0 && req_y == 0))
                $error("matte_window5 received an unexpected SOF marker");
            if (s_axis_tlast !== (req_x == X_BITS'(width_now - 1)))
                $error("matte_window5 received an unexpected EOL marker");
        end
    // synthesis translate_on
endmodule
