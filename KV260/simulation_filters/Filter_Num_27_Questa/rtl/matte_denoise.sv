// Edge-aware horizontal and vertical IIR stages for the portrait profiles.
// Differences above GATE (8-bit channel units) immediately start a new region.
// Each accepted horizontal sample is paired with its previous-row state.
module matte_denoise #(
    parameter integer FRAME_WIDTH = 2048,
    parameter integer GATE = 20,
    parameter integer SHIFT = 3
) (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [1:0]  profile,
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire        s_axis_tuser,
    input  wire        s_axis_tlast,
    output reg  [31:0] m_axis_tdata,
    output reg         m_axis_tvalid,
    input  wire        m_axis_tready,
    output reg         m_axis_tuser,
    output reg         m_axis_tlast,
    output reg  [1:0]  m_profile
);
    localparam integer ADDR_WIDTH = FRAME_WIDTH > 1 ? $clog2(FRAME_WIDTH) : 1;

    // Advance toward the sample by ceil(distance / 2**SHIFT), so a stationary
    // input converges to its exact value even near the 8-bit rounding limit.
    function automatic [23:0] blend(input [23:0] pixel, input [23:0] previous);
        reg [7:0] p, q, step_size;
        reg [8:0] magnitude;
        reg [23:0] mixed;
        reg edge_found;
        integer channel;
        begin
            edge_found = 1'b0;
            for (channel = 0; channel < 3; channel = channel + 1) begin
                p = pixel[8*channel +: 8];
                q = previous[8*channel +: 8];
                magnitude = p >= q ? {1'b0,p} - {1'b0,q} : {1'b0,q} - {1'b0,p};
                if (magnitude > 9'(GATE))
                    edge_found = 1'b1;
                step_size = 8'((magnitude + 9'((1 << SHIFT) - 1)) >> SHIFT);
                mixed[8*channel +: 8] = p >= q ? q + step_size : q - step_size;
            end
            blend = edge_found ? pixel : mixed;
        end
    endfunction

    reg [ADDR_WIDTH-1:0] x, h_x;
    reg [1:0] frame_profile, h_profile;
    reg first_row, h_first, h_valid, h_user, h_last;
    reg [23:0] horizontal;
    reg [31:0] h_original;
    wire out_ready = !m_axis_tvalid || m_axis_tready;
    assign s_axis_tready = aresetn && (!h_valid || out_ready);
    wire take_input = s_axis_tvalid && s_axis_tready;
    wire take_horizontal = aresetn && h_valid && out_ready;
    wire [1:0] input_profile = s_axis_tuser ? profile : frame_profile;
    wire [23:0] input_rgb = {s_axis_tdata[29:22], s_axis_tdata[19:12], s_axis_tdata[9:2]};

    // First-row selection makes the RAM contents following reset irrelevant.
    // Forward simultaneous same-address writes explicitly (one-column frames).
    reg [23:0] previous_line [0:FRAME_WIDTH-1];
    reg [23:0] ram_q, forwarded;
    reg use_forward;
    wire [23:0] above = use_forward ? forwarded : ram_q;
    wire [23:0] vertical = h_first ? horizontal : blend(horizontal, above);
    always @(posedge aclk) begin
        if (take_input) begin
            ram_q <= previous_line[x];
            use_forward <= take_horizontal && h_x == x;
            forwarded <= vertical;
        end
        if (take_horizontal)
            previous_line[h_x] <= vertical;
    end

    always @(posedge aclk) begin
        if (!aresetn) begin
            x <= 0;
            first_row <= 1'b1;
            frame_profile <= 0;
            h_valid <= 1'b0;
            m_axis_tvalid <= 1'b0;
        end else begin
            if (s_axis_tready) begin
                h_valid <= s_axis_tvalid;
                if (s_axis_tvalid) begin
                    h_x <= x;
                    h_first <= s_axis_tuser || first_row;
                    h_user <= s_axis_tuser;
                    h_last <= s_axis_tlast;
                    h_original <= s_axis_tdata;
                    h_profile <= input_profile;
                    frame_profile <= input_profile;
                    horizontal <= (x == 0) ? input_rgb : blend(input_rgb, horizontal);
                    if (s_axis_tlast) begin
                        x <= 0;
                        first_row <= 1'b0;
                    end else begin
                        x <= x + 1'b1;
                        if (s_axis_tuser)
                            first_row <= 1'b1;
                    end
                end
            end
            if (out_ready) begin
                m_axis_tvalid <= h_valid;
                if (h_valid) begin
                    m_axis_tuser <= h_user;
                    m_axis_tlast <= h_last;
                    m_profile <= h_profile;
                    m_axis_tdata <= h_profile == 2'd1 ? h_original :
                        {2'b00, vertical[23:16], 2'b00, vertical[15:8], 2'b00, vertical[7:0], 2'b00};
                end
            end
        end
    end
endmodule
