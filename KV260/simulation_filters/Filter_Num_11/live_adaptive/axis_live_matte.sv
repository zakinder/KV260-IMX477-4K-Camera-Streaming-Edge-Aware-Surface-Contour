// Frame-adaptive portrait grade. Each populated channel-order class learns
// up to six RGB centroids. Strict R>G>B is the warm/skin candidate class.
// Non-overlapping green ranges ensure distinct skin centroids. The remaining
// classes use their middle channel for ordering. No calibration or ROM.
module axis_live_matte #(
    parameter integer FRAME_WIDTH = 2048, FRAME_HEIGHT = 1152
) (
    input logic aclk, aresetn,
    input logic [31:0] s_axis_tdata,
    input logic s_axis_tvalid, s_axis_tuser, s_axis_tlast,
    output logic s_axis_tready,
    output logic [31:0] m_axis_tdata,
    output logic m_axis_tvalid, m_axis_tuser, m_axis_tlast,
    input logic m_axis_tready
);
    localparam int CLASSES = 7, TONES = 6, BINS = CLASSES*256;
    localparam int CW = $clog2(FRAME_WIDTH*FRAME_HEIGHT+1);
    typedef logic [CW-1:0] count_t;
    typedef logic [CW+7:0] sum_t;
    typedef struct packed {count_t n; sum_t r, g, b;} stats_t;
    typedef enum logic [1:0] {CLEAR, STREAM, LEARN} state_t;
    state_t state;
    stats_t hist [BINS], group_sum;
    logic [23:0] palette [CLASSES][TONES];
    logic [7:0] upper_bound [CLASSES][TONES];
    logic [2:0] used [CLASSES];
    logic [8:0] occupied [CLASSES];
    count_t population [CLASSES];
    logic [2:0] scan_class, slot;
    logic [7:0] scan_level;
    logic [8:0] seen;
    count_t assigned;
    int unsigned row_number;

    wire [7:0] r = s_axis_tdata[29:22], g = s_axis_tdata[19:12], b = s_axis_tdata[9:2];
    logic [2:0] kind;
    logic [7:0] level;
    always_comb begin
        if (r == g && g == b) begin kind=6; level=g; end
        else if (r > g && g > b) begin kind=0; level=g; end
        else if (r >= b && b >= g) begin kind=1; level=b; end
        else if (g >= r && r >= b) begin kind=2; level=r; end
        else if (g >= b && b >= r) begin kind=3; level=b; end
        else if (b >= r && r >= g) begin kind=4; level=r; end
        else begin kind=5; level=g; end
    end

    // Median of three consecutive same-class samples suppresses small
    // within-band noise without blending across a channel-order boundary.
    logic [23:0] prev_rgb, older_rgb;
    logic [7:0] prev_level, older_level;
    logic [2:0] prev_kind, older_kind;
    logic [1:0] history;
    logic [23:0] sample_rgb;
    logic [7:0] sample_level;
    always_comb begin
        sample_rgb = {r,g,b};
        sample_level = level;
        if (history == 2 && !s_axis_tuser && kind == prev_kind && kind == older_kind) begin
            if ((older_level < prev_level && prev_level < level) ||
                (level < prev_level && prev_level < older_level) ||
                (older_level == prev_level && level != prev_level)) begin
                sample_rgb = prev_rgb;
                sample_level = prev_level;
            end else if ((prev_level < older_level && older_level < level) ||
                         (level < older_level && older_level < prev_level)) begin
                sample_rgb = older_rgb;
                sample_level = older_level;
            end
        end
    end
    always_ff @(posedge aclk) begin
        if (!aresetn) history <= 0;
        else if (s_axis_tready && s_axis_tvalid) begin
            older_rgb <= prev_rgb;
            older_level <= prev_level;
            older_kind <= prev_kind;
            prev_rgb <= {r,g,b};
            prev_level <= level;
            prev_kind <= kind;
            if (s_axis_tlast) history <= 0;
            else if (s_axis_tuser || history == 0) history <= 1;
            else history <= 2;
        end
    end

    // Lift learned display centroids into the available RGB8 highlight range.
    // Integer square root is evaluated only during inter-frame palette fitting.
    function automatic logic [7:0] lift(input logic [7:0] value);
        logic [15:0] target, square;
        logic [7:0] root, candidate;
        target = {8'b0,value} * 8'hff;
        root = 0;
        for (int bit_index=7; bit_index>=0; bit_index--) begin
            candidate = root | (8'b1 << bit_index);
            square = candidate * candidate;
            if (square <= target) root = candidate;
        end
        return root;
    endfunction
    wire [10:0] addr = state == STREAM ? {kind,sample_level} : {scan_class,scan_level};
    wire stats_t bin_data = hist[addr];
    stats_t merged;
    always_comb begin
        merged.n = group_sum.n + bin_data.n;
        merged.r = group_sum.r + bin_data.r;
        merged.g = group_sum.g + bin_data.g;
        merged.b = group_sum.b + bin_data.b;
    end

    wire [2:0] bands = occupied[scan_class] >= TONES ? 3'd6 : occupied[scan_class][2:0];
    wire [8:0] bins_left = occupied[scan_class] - seen - 1'b1;
    wire [2:0] bands_left = bands - slot - 1'b1;
    // Close near the next population quantile, reserving a populated bin for
    // every remaining tone, even if one brightness level dominates the frame.
    wire close_group = bins_left == bands_left ||
        (bands_left != 0 && (64'(assigned)+64'(merged.n))*64'(bands)
         >= 64'(population[scan_class])*(64'(slot)+1));
    logic [23:0] mapped;
    always_comb begin
        mapped = {r,g,b};
        for (int i=TONES-1; i>=0; i--) begin
            if (i < used[kind] && (sample_level <= upper_bound[kind][i] || i+1 == used[kind]))
                mapped = palette[kind][i];
        end
    end
    assign s_axis_tready = state == STREAM && (!m_axis_tvalid || m_axis_tready);
    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            state <= CLEAR;
            scan_class <= 0;
            scan_level <= 0;
            row_number <= 0;
            m_axis_tvalid <= 0;
            slot <= 0;
            seen <= 0;
            assigned <= 0;
            group_sum <= '0;
            for (int k=0; k<CLASSES; k++) begin
                used[k] <= 0;
                occupied[k] <= 0;
                population[k] <= 0;
            end
        end else begin
            if (m_axis_tready) m_axis_tvalid <= 0;
            if (state == STREAM) begin
                if (s_axis_tready && s_axis_tvalid) begin
                    m_axis_tvalid <= 1;
                    m_axis_tuser <= s_axis_tuser;
                    m_axis_tlast <= s_axis_tlast;
                    m_axis_tdata <= {2'b0,mapped[23:16],2'b0,mapped[15:8],2'b0,mapped[7:0],2'b0};
                    hist[addr] <= {count_t'(bin_data.n+1'b1),sum_t'(bin_data.r+sample_rgb[23:16]),
                                   sum_t'(bin_data.g+sample_rgb[15:8]),sum_t'(bin_data.b+sample_rgb[7:0])};
                    population[kind] <= population[kind]+1'b1;
                    if (bin_data.n == 0) occupied[kind] <= occupied[kind]+1'b1;
                    if (s_axis_tlast) begin
                        if (row_number == FRAME_HEIGHT-1) begin
                            row_number <= 0;
                            state <= LEARN;
                        end else row_number <= row_number+1;
                    end
                end
            end else begin
                hist[addr] <= '0;
                if (state == LEARN && bin_data.n != 0) begin
                    seen <= seen+1'b1;
                    if (close_group) begin
                        palette[scan_class][slot] <= {lift(8'(merged.r/merged.n)),
                            lift(8'(merged.g/merged.n)),lift(8'(merged.b/merged.n))};
                        upper_bound[scan_class][slot] <= scan_level;
                        assigned <= assigned+merged.n;
                        slot <= slot+1'b1;
                        group_sum <= '0;
                    end else group_sum <= merged;
                end
                scan_level <= scan_level+1'b1;
                if (scan_level == 255) begin
                    if (state == LEARN) used[scan_class] <= bands;
                    occupied[scan_class] <= 0;
                    population[scan_class] <= 0;
                    group_sum <= '0;
                    assigned <= 0;
                    seen <= 0;
                    slot <= 0;
                    if (scan_class == CLASSES-1) begin
                        state <= STREAM;
                        scan_class <= 0;
                    end else scan_class <= scan_class+1'b1;
                end
            end
        end
    end
endmodule
