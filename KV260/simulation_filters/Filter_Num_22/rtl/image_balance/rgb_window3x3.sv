// Read one completed row ahead to form a 3x3 neighbourhood, replicating the
// closest valid sample at each border. Four circular line buffers permit
// uninterrupted input while the previous row (or frame) drains.
module rgb_window3x3 #(
    parameter int DW = 8,
    parameter int MAX_W = 4096,
    parameter int XW = $clog2(MAX_W+2),
    parameter int YW = 13
)(
    input  logic clk, rst_n,
    input  logic [XW-1:0] cfg_width,
    input  logic [YW-1:0] cfg_height,
    input  logic s_valid, s_sof, s_eol,
    input  logic [DW-1:0] s_r, s_g, s_b,
    output logic m_valid, m_sof, m_eol, sts_overrun,
    output logic [3*DW-1:0] w [9]
);
    typedef logic [3*DW-1:0] px_t;
    logic [1:0] write_bank, centre_bank;
    logic [XW-1:0] write_x, read_x;
    logic [YW-1:0] write_y;
    logic [3:0] first_row, last_row;
    wire [1:0] above_bank = centre_bank - 2'd1;
    wire [1:0] below_bank = centre_bank + 2'd1;
    wire read_column = centre_bank != write_bank &&
                       (last_row[centre_bank] || below_bank != write_bank);
    wire last_column = read_x == cfg_width - 1'b1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            write_x <= '0;
            write_y <= '0;
            write_bank <= '0;
            first_row <= '0;
            last_row <= '0;
            sts_overrun <= 1'b0;
        end else if (s_valid) begin
            // Legal streams have one SOF on the first sample and EOL on
            // every last column. Data gaps never advance these counters.
            if ((s_eol != (write_x == cfg_width - 1'b1)) ||
                (s_sof != (write_x == 0 && write_y == 0)) ||
                (read_column && !first_row[centre_bank] && write_bank == above_bank))
                sts_overrun <= 1'b1;
            if (write_x == cfg_width - 1'b1) begin
                first_row[write_bank] <= (write_y == 0);
                last_row[write_bank] <= (write_y == cfg_height - 1'b1);
                write_y <= (write_y == cfg_height - 1'b1) ? '0 : write_y + 1'b1;
                write_x <= '0;
                write_bank <= write_bank + 2'd1;
            end else write_x <= write_x + 1'b1;
        end
    end

    px_t read_data [4];
    for (genvar bank = 0; bank < 4; bank++) begin : line_ram
        px_t memory [MAX_W];
        always_ff @(posedge clk) begin
            if (s_valid && write_bank == bank)
                memory[write_x] <= {s_r, s_g, s_b};
            if (read_column)
                read_data[bank] <= memory[read_x];
        end
    end

    // Delay row-bank selectors and tags alongside the synchronous RAM data.
    logic q_valid, q_first, q_first_row, q_last;
    logic [1:0] q_top, q_mid, q_bottom;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            read_x <= '0;
            centre_bank <= '0;
            q_valid <= 1'b0;
            q_first <= 1'b0;
            q_first_row <= 1'b0;
            q_last <= 1'b0;
        end else begin
            q_valid <= read_column;
            if (read_column) begin
                q_first <= read_x == 0;
                q_first_row <= first_row[centre_bank];
                q_last <= last_column;
                if (last_column) begin
                    read_x <= '0;
                    centre_bank <= below_bank;
                end else read_x <= read_x + 1'b1;
            end
        end
    end
    always_ff @(posedge clk) begin
        q_top <= first_row[centre_bank] ? centre_bank : above_bank;
        q_mid <= centre_bank;
        q_bottom <= last_row[centre_bank] ? centre_bank : below_bank;
    end

    // A new column is the right neighbour of the previous one. Emit the
    // replicated right edge on the cycle after EOL, which can also accept
    // the first column of the next row. This includes single-column rows.
    px_t next_col [3], centre_col [3], left_col [3];
    assign next_col[0] = read_data[q_top];
    assign next_col[1] = read_data[q_mid];
    assign next_col[2] = read_data[q_bottom];
    logic emit_last, centre_first, centre_sof;
    wire emit_window = emit_last || (q_valid && !q_first);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            emit_last <= 1'b0;
            centre_first <= 1'b0;
            centre_sof <= 1'b0;
            {m_valid,m_sof,m_eol} <= '0;
        end else begin
            emit_last <= q_valid && q_last;
            if (q_valid) begin
                centre_first <= q_first;
                centre_sof <= q_first && q_first_row;
            end
            m_valid <= emit_window;
            m_sof <= emit_window && centre_sof;
            m_eol <= emit_last;
        end
    end
    always_ff @(posedge clk) begin
        for (int r=0; r<3; r++) begin
            if (q_valid) begin
                left_col[r] <= centre_col[r];
                centre_col[r] <= next_col[r];
            end
            if (emit_window) begin
                w[3*r]   <= centre_first ? centre_col[r] : left_col[r];
                w[3*r+1] <= centre_col[r];
                w[3*r+2] <= emit_last ? centre_col[r] : next_col[r];
            end
        end
    end

endmodule
