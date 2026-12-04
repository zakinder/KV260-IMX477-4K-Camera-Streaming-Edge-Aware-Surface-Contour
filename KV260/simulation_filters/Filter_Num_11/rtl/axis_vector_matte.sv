// RGB10 AXI4-Stream in and out. Each accepted SOF selects the frame's grade.
// 0 = general portrait; 1 = geometric color chart; 2 = low-key matte portrait.
// The low two input bits per channel are discarded by the RGB8 grading stage.
module axis_vector_matte #(
    parameter integer FRAME_WIDTH  = 2048,
    parameter integer FRAME_HEIGHT = 1152,
    parameter bit MATCH_PREVIEW_RGB = 1'b1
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
    output reg         m_axis_tlast
);
    wire [599:0] taps;
    wire [1:0] window_profile;
    wire window_valid, window_user, window_last;
    wire middle_ready;
    reg middle_valid, middle_user, middle_last;
    reg [1:0] middle_profile;
    reg [23:0] middle_chart_rgb;
    wire advance = !middle_valid || middle_ready;

    wire [31:0] denoised;
    wire [1:0] denoised_profile;
    wire denoised_valid, denoised_ready, denoised_user, denoised_last;
    matte_denoise #(.FRAME_WIDTH(FRAME_WIDTH)) denoise (
        .aclk(aclk), .aresetn(aresetn), .profile(profile),
        .s_axis_tdata(s_axis_tdata), .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready), .s_axis_tuser(s_axis_tuser), .s_axis_tlast(s_axis_tlast),
        .m_axis_tdata(denoised), .m_axis_tvalid(denoised_valid), .m_axis_tready(denoised_ready),
        .m_axis_tuser(denoised_user), .m_axis_tlast(denoised_last), .m_profile(denoised_profile)
    );

    matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT)) window (
        .aclk(aclk), .aresetn(aresetn), .profile(denoised_profile),
        .s_axis_tdata(denoised), .s_axis_tvalid(denoised_valid),
        .s_axis_tready(denoised_ready), .s_axis_tuser(denoised_user),
        .s_axis_tlast(denoised_last), .m_taps(taps),
        .m_valid(window_valid), .m_ready(advance), .m_profile(window_profile),
        .m_user(window_user), .m_last(window_last)
    );

    // Five 11-bit row sums per component. Keep arithmetic unsigned throughout.
    reg [10:0] row_sum [0:2][0:4];
    reg [12:0] total [0:2];
    reg [23:0] mean_rgb;
    genvar c, r;
    generate
        for (c = 0; c < 3; c = c+1) begin : component
            for (r = 0; r < 5; r = r+1) begin : row
                wire [7:0] p [0:4];
                for (genvar x = 0; x < 5; x = x+1) begin : col
                    assign p[x] = taps[(5*r+x)*24 + 8*c +: 8];
                end
                always @(posedge aclk)
                    if (advance)
                        row_sum[c][r] <= {3'b0,p[0]} + {3'b0,p[1]} +
                                         {3'b0,p[2]} + {3'b0,p[3]} + {3'b0,p[4]};
            end
            always @(posedge aclk)
                if (advance)
                    total[c] <= {2'b0,row_sum[c][0]} + {2'b0,row_sum[c][1]} +
                                {2'b0,row_sum[c][2]} + {2'b0,row_sum[c][3]} +
                                {2'b0,row_sum[c][4]};

            // Exact floor((sum+12)/25) over sum=0..6375. 25*5243=2^17+3.
            wire [12:0] rounded_sum = total[c] + 13'd12;
            wire [25:0] product = rounded_sum * 13'd5243;
            always @(posedge aclk)
                if (advance)
                    mean_rgb[8*c +: 8] <= product[24:17];
        end
    endgenerate

    reg [3:0] valid_pipe, sof_pipe, eol_pipe;
    reg [1:0] profile_pipe [0:3];
    wire [23:0] chart_color, portrait_color, broad_rgb;
    reg [23:0] local_q, broad_q, chart_q;
    matte_chart_pregrade chart_base (.aclk(aclk), .advance(advance), .taps(taps),
                                    .rgb(chart_color));
    matte_context #(.FRAME_WIDTH(FRAME_WIDTH)) broad_context (
        .aclk(aclk), .aresetn(aresetn), .advance(advance),
        .valid(valid_pipe[2]), .sof(sof_pipe[2]), .eol(eol_pipe[2]),
        .rgb(mean_rgb), .broad_rgb(broad_rgb)
    );
    // Keep both portrait features together at the decision tree input.
    always @(posedge aclk)
        if (advance) begin
            local_q <= mean_rgb;
            broad_q <= broad_rgb;
            chart_q <= chart_color;
        end
    matte_portrait portrait (.aclk(aclk), .advance(advance),
                             .rgb(local_q), .broad_rgb(broad_q),
                             .low_key(profile_pipe[3] == 2'd2), .color(portrait_color));

    // One clock enable holds all data and frame metadata under backpressure.
    // Payload registers need no reset. The valid bits reject their old contents.
    integer k;
    always @(posedge aclk) begin
        if (!aresetn) begin
            valid_pipe    <= 0;
            middle_valid <= 0;
            middle_user  <= 0;
            middle_last  <= 0;
        end else if (advance) begin
            valid_pipe <= {valid_pipe[2:0],window_valid};
            sof_pipe   <= {sof_pipe[2:0],window_user};
            eol_pipe   <= {eol_pipe[2:0],window_last};
            profile_pipe[0] <= window_profile;
            for (k = 1; k < 4; k = k+1) begin
                profile_pipe[k] <= profile_pipe[k-1];
            end
            middle_valid   <= valid_pipe[3];
            middle_user    <= sof_pipe[3];
            middle_last    <= eol_pipe[3];
            middle_profile <= profile_pipe[3];
            middle_chart_rgb <= chart_q;
        end
    end
    // Chart references pass through a JPEG color-space round trip between
    // the two spatial passes. Carry portrait RGB and all frame metadata over
    // its four enabled clock edges before handing pixels to the second window.
    wire second_ready;
    reg [3:0] bridge_valid, bridge_user, bridge_last;
    reg [1:0] bridge_profile [0:3];
    reg [23:0] bridge_rgb [0:3];
    wire bridge_advance = !bridge_valid[3] || second_ready;
    assign middle_ready = bridge_advance;
    wire [23:0] converted;
    matte_jpeg_color color_roundtrip (.aclk(aclk), .advance(bridge_advance),
                                     .rgb(middle_chart_rgb), .color(converted));
    integer b;
    always @(posedge aclk) begin
        if (!aresetn)
            bridge_valid <= 0;
        else if (bridge_advance) begin
            bridge_valid <= {bridge_valid[2:0],middle_valid};
            bridge_user <= {bridge_user[2:0],middle_user};
            bridge_last <= {bridge_last[2:0],middle_last};
            bridge_profile[0] <= middle_profile;
            // The classifier's registered subtree outputs belong to middle_valid.
            // The bridge captures its decoded color when it consumes that slot.
            bridge_rgb[0] <= portrait_color;
            for (b=1; b<4; b=b+1) begin
                bridge_profile[b] <= bridge_profile[b-1];
                bridge_rgb[b] <= bridge_rgb[b-1];
            end
        end
    end
    wire [23:0] second_rgb = bridge_profile[3] == 2'd1 ? converted : bridge_rgb[3];
    wire [31:0] second_data = {2'b0,second_rgb[23:16],2'b0,second_rgb[15:8],2'b0,second_rgb[7:0],2'b0};

    // The second window sees completed portrait bands or pregraded chart RGB.
    // Its backpressure is independent of the first-window arithmetic pipeline.
    wire [599:0] finish_taps;
    wire [1:0] finish_profile;
    wire finish_valid, finish_user, finish_last;
    wire finish_advance = !m_axis_tvalid || m_axis_tready;
    matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT),
                    .TAP_SPACING(2)) finish_window (
        .aclk(aclk), .aresetn(aresetn), .profile(bridge_profile[3]),
        .s_axis_tdata(second_data), .s_axis_tvalid(bridge_valid[3]),
        .s_axis_tready(second_ready), .s_axis_tuser(bridge_user[3]), .s_axis_tlast(bridge_last[3]),
        .m_taps(finish_taps), .m_valid(finish_valid), .m_ready(finish_advance),
        .m_profile(finish_profile), .m_user(finish_user), .m_last(finish_last)
    );

    wire [23:0] normalized, chart_final, clean_band;
    matte_range_filter chart_smooth (.aclk(aclk), .advance(finish_advance),
                                     .taps(finish_taps), .rgb(normalized));
    matte_chart #(.MATCH_PREVIEW_RGB(MATCH_PREVIEW_RGB)) chart_grade (.aclk(aclk), .advance(finish_advance),
                             .rgb(normalized), .color(chart_final));
    matte_band_clean portrait_finish (.aclk(aclk), .advance(finish_advance),
                                      .taps(finish_taps), .color(clean_band));

    // Chart smoothing and quantization consume five plus three enabled clocks.
    // Delay the three-stage portrait result by the remaining five clocks.
    reg [23:0] band_delay [0:4];
    reg [7:0] end_valid, end_user, end_last, end_chart;
    wire [23:0] result = end_chart[7] ? chart_final : band_delay[4];
    integer n;
    always @(posedge aclk) begin
        if (!aresetn) begin
            end_valid <= 0;
            m_axis_tvalid <= 0;
            m_axis_tuser <= 0;
            m_axis_tlast <= 0;
        end else if (finish_advance) begin
            end_valid <= {end_valid[6:0],finish_valid};
            end_user  <= {end_user[6:0],finish_user};
            end_last  <= {end_last[6:0],finish_last};
            end_chart <= {end_chart[6:0],(finish_profile == 2'd1)};
            band_delay[0] <= clean_band;
            for (n=1; n<5; n=n+1)
                band_delay[n] <= band_delay[n-1];
            m_axis_tvalid <= end_valid[7];
            m_axis_tuser  <= end_user[7];
            m_axis_tlast  <= end_last[7];
            m_axis_tdata <= {2'b00,result[23:16],2'b00,result[15:8],2'b00,result[7:0],2'b00};
        end
    end
endmodule
