module axis_chart_runtime #(
    parameter integer FRAME_WIDTH = 3840,
    parameter integer FRAME_HEIGHT = 2160
) (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [15:0] active_width, active_height,
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire        s_axis_tuser,
    input  wire        s_axis_tlast,
    output wire  [31:0] m_axis_tdata,
    output wire         m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire         m_axis_tuser,
    output wire         m_axis_tlast
);
    // Hold geometry until the last output row is accepted, including JPEG drain.
    reg [15:0] width_q, height_q, output_row;
    reg busy;
    wire geometry_ok = active_width != 0 && 32'(active_width) <= FRAME_WIDTH &&
                       active_height != 0 && 32'(active_height) <= FRAME_HEIGHT;
    wire allow_input = s_axis_tuser ? (!busy && geometry_ok) : busy;
    wire input_ready;
    assign s_axis_tready = input_ready && allow_input;
    always @(posedge aclk) begin
        if (!aresetn) begin
            busy <= 0;
            width_q <= 1;
            height_q <= 1;
            output_row <= 0;
        end else begin
            if (s_axis_tvalid && s_axis_tready && s_axis_tuser) begin
                width_q <= active_width;
                height_q <= active_height;
                busy <= 1;
            end
            if (m_axis_tvalid && m_axis_tready && m_axis_tlast) begin
                if (output_row == height_q-1'b1) begin
                    busy <= 0;
                    output_row <= 0;
                end else output_row <= output_row+1'b1;
            end
        end
    end
    wire [599:0] taps;
    wire window_valid, window_user, window_last;
    wire [31:0] denoised;
    wire [1:0] denoised_profile;
    wire denoised_valid, denoised_ready, denoised_user, denoised_last;
    matte_denoise #(.FRAME_WIDTH(FRAME_WIDTH)) denoise (
        .aclk(aclk), .aresetn(aresetn), .profile(2'd1),
        .s_axis_tdata(s_axis_tdata), .s_axis_tvalid(s_axis_tvalid && allow_input),
        .s_axis_tready(input_ready), .s_axis_tuser(s_axis_tuser), .s_axis_tlast(s_axis_tlast),
        .m_axis_tdata(denoised), .m_axis_tvalid(denoised_valid), .m_axis_tready(denoised_ready),
        .m_axis_tuser(denoised_user), .m_axis_tlast(denoised_last), .m_profile(denoised_profile)
    );

    matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT), .RUNTIME_SIZE(1),
                    .CONTEXT_SPACING(0)) window (
        .aclk(aclk), .active_width(width_q), .active_height(height_q), .aresetn(aresetn), .profile(denoised_profile),
        .s_axis_tdata(denoised), .s_axis_tvalid(denoised_valid),
        .s_axis_tready(denoised_ready), .s_axis_tuser(denoised_user),
        .s_axis_tlast(denoised_last), .m_taps(taps), .m_context_taps(),
        .m_valid(window_valid), .m_ready(advance), .m_profile(),
        .m_user(window_user), .m_last(window_last)
    );

    wire [23:0] chart_color, second_rgb;
    wire second_valid, second_ready, second_user, second_last;
    wire [1:0] second_profile;
    wire middle_ready;
    reg [2:0] valid_q, user_q, last_q;
    wire advance = !valid_q[2] || middle_ready;
    always @(posedge aclk) begin
        if (!aresetn) valid_q <= 0;
        else if (advance) begin
            valid_q <= {valid_q[1:0],window_valid};
            user_q <= {user_q[1:0],window_user};
            last_q <= {last_q[1:0],window_last};
        end
    end
    matte_chart_pregrade chart_base (.aclk(aclk), .advance(advance), .taps(taps),
                                    .rgb(chart_color));
    matte_jpeg_q100 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT), .RUNTIME_SIZE(1)) intermediate_codec (
        .aclk(aclk), .active_width(width_q), .active_height(height_q), .aresetn(aresetn),
        .s_rgb(chart_color),
        .s_profile(2'd1), .s_valid(valid_q[2]), .s_ready(middle_ready),
        .s_user(user_q[2]), .s_last(last_q[2]),
        .m_rgb(second_rgb), .m_profile(second_profile), .m_valid(second_valid),
        .m_ready(second_ready), .m_user(second_user), .m_last(second_last)
    );
    wire [31:0] second_data = {2'b0,second_rgb[23:16],2'b0,second_rgb[15:8],2'b0,second_rgb[7:0],2'b0};

    // The second window sees pregraded chart RGB.
    // Its backpressure is independent of the first-window arithmetic pipeline.
    wire [599:0] finish_taps;
    wire [1:0] finish_profile;
    wire finish_valid, finish_user, finish_last;
    reg raw_valid, raw_user, raw_last, raw_chart;
    reg [23:0] raw_rgb;
    wire raw_ready;
    wire finish_advance = !raw_valid || raw_ready;
    matte_window5 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT), .RUNTIME_SIZE(1),
                    .TAP_SPACING(2), .CONTEXT_SPACING(0)) finish_window (
        .aclk(aclk), .active_width(width_q), .active_height(height_q), .aresetn(aresetn), .profile(second_profile),
        .s_axis_tdata(second_data), .s_axis_tvalid(second_valid),
        .s_axis_tready(second_ready), .s_axis_tuser(second_user), .s_axis_tlast(second_last),
        .m_taps(finish_taps), .m_context_taps(), .m_valid(finish_valid), .m_ready(finish_advance),
        .m_profile(finish_profile), .m_user(finish_user), .m_last(finish_last)
    );

    wire [23:0] normalized, chart_final;
    matte_range_filter chart_smooth (.aclk(aclk), .advance(finish_advance),
                                     .taps(finish_taps), .rgb(normalized));
    matte_chart #(.MATCH_PREVIEW_RGB(1'b0),
                  .NEUTRAL_ENDPOINTS(1'b0)) chart_grade (.aclk(aclk), .advance(finish_advance),
                             .rgb(normalized), .color(chart_final));


    // Chart smoothing and quantization consume five plus three enabled clocks.
    reg [7:0] end_valid, end_user, end_last, end_chart;

    always @(posedge aclk) begin
        if (!aresetn) begin
            end_valid <= 0;
            raw_valid <= 0;
            raw_user <= 0;
            raw_last <= 0;
        end else if (finish_advance) begin
            end_valid <= {end_valid[6:0],finish_valid};
            end_user  <= {end_user[6:0],finish_user};
            end_last  <= {end_last[6:0],finish_last};
            end_chart <= {end_chart[6:0],(finish_profile == 2'd1)};

            raw_valid <= end_valid[7];
            raw_user  <= end_user[7];
            raw_last  <= end_last[7];
            raw_rgb <= chart_final;
            raw_chart <= end_chart[7];
        end
    end
    wire [23:0] clean_rgb, output_rgb;
    wire clean_ready, clean_valid, clean_chart, clean_user, clean_last;
    wire [23:0] raw_guide;
    reg [23:0] guide_pipe [0:7];
    reg [23:0] aligned_guide;
    assign raw_guide = aligned_guide;
    integer i;
    always @(posedge aclk) if (finish_advance) begin
        guide_pipe[0] <= finish_taps[24*12 +: 24];
        for (i=1; i<8; i=i+1)
            guide_pipe[i] <= guide_pipe[i-1];
        aligned_guide <= guide_pipe[7];
    end
    matte_chart_clean #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT), .RUNTIME_SIZE(1),
                      .CHART_VOTING(1'b1)) cleanup (
        .aclk(aclk), .active_width(width_q), .active_height(height_q), .aresetn(aresetn), .s_rgb(raw_rgb), .s_guide(raw_guide), .s_chart(raw_chart),
        .s_valid(raw_valid), .s_ready(raw_ready), .s_user(raw_user), .s_last(raw_last),
        .m_rgb(clean_rgb), .m_chart(clean_chart), .m_valid(clean_valid),
        .m_ready(clean_ready), .m_user(clean_user), .m_last(clean_last)
    );
    matte_jpeg_q100 #(.FRAME_WIDTH(FRAME_WIDTH), .FRAME_HEIGHT(FRAME_HEIGHT), .RUNTIME_SIZE(1)) final_codec (
        .aclk(aclk), .active_width(width_q), .active_height(height_q), .aresetn(aresetn), .s_rgb(clean_rgb),
        .s_profile({1'b0,clean_chart}), .s_valid(clean_valid), .s_ready(clean_ready),
        .s_user(clean_user), .s_last(clean_last), .m_rgb(output_rgb), .m_profile(),
        .m_valid(m_axis_tvalid), .m_ready(m_axis_tready),
        .m_user(m_axis_tuser), .m_last(m_axis_tlast)
    );
    assign m_axis_tdata = {2'b0,output_rgb[23:16],2'b0,output_rgb[15:8],2'b0,output_rgb[7:0],2'b0};
endmodule
